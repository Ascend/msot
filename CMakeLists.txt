cmake_minimum_required(VERSION 3.13)
project(msopt)
set(CMAKE_SKIP_RPATH TRUE)

get_filename_component(ROOT_DIR ${CMAKE_CURRENT_LIST_DIR} ABSOLUTE)

# 检查是否可用 ccache
find_program(CCACHE_PROGRAM ccache)
if(CCACHE_PROGRAM)
    message(STATUS "Using ccache: ${CCACHE_PROGRAM}")
    set(CMAKE_C_COMPILER_LAUNCHER ${CCACHE_PROGRAM})
    set(CMAKE_CXX_COMPILER_LAUNCHER ${CCACHE_PROGRAM})
else()
    message(STATUS "ccache not found, using native compiler.")
endif()

# 检查是否可用 python
find_program(PYTHON NAMES python3 python)
if(NOT PYTHON)
    message(FATAL_ERROR "Could not find python3 or python in PATH!")
else()
    message(STATUS "Found Python: ${PYTHON}")
endif()

# 为了适用于工程本身构建，也适用于其它工程调用此工程，CMAKE_INSTALL_PREFIX的判断方式需要判断是否未设定或者系统默认路径
if (${CMAKE_INSTALL_PREFIX} STREQUAL "/usr/local" OR ${CMAKE_INSTALL_PREFIX} STREQUAL "/usr" OR NOT DEFINED CMAKE_INSTALL_PREFIX)
    set(CMAKE_INSTALL_PREFIX ${ROOT_DIR}/output CACHE STRING "install prefix" FORCE)
    message(STATUS "No install prefix selected, default to ${CMAKE_INSTALL_PREFIX}")
endif()
file(MAKE_DIRECTORY ${CMAKE_INSTALL_PREFIX})

option(BUILD_TESTS "build unit tests" OFF)
option(MSOT_NO_GIT "Avoid git repo dependence; use pre-staged resources" OFF)
if(BUILD_TESTS)
    set(BUILD_ARG test)
endif()

# 顶层总包支持的子工具列表。排除能力按这些 CMake 模块粒度生效，
# 其中 msopgen 模块会同时产出 msopgen 与 msopst 两个 whl。
set(MSOT_VALID_TOOLS msdebug mskl mskpp msopgen msopprof mssanitizer)

# CMake 直接调用时也可以使用该变量；build.py 的 --exclude-tools 会透传到这里。
set(MSOT_EXCLUDE_TOOLS "" CACHE STRING "Comma-separated msOT sub-tools excluded from build/package")

# 将用户传入的逗号分隔字符串归一化为列表：去空、转小写、去重，并做白名单校验。
set(MSOT_EXCLUDED_TOOL_LIST "")
if(MSOT_EXCLUDE_TOOLS)
    string(REPLACE "," ";" MSOT_EXCLUDE_TOOL_RAW_LIST "${MSOT_EXCLUDE_TOOLS}")
    foreach(TOOL_NAME IN LISTS MSOT_EXCLUDE_TOOL_RAW_LIST)
        string(STRIP "${TOOL_NAME}" TOOL_NAME)
        string(TOLOWER "${TOOL_NAME}" TOOL_NAME)
        if(TOOL_NAME STREQUAL "")
            continue()
        endif()
        list(FIND MSOT_VALID_TOOLS "${TOOL_NAME}" TOOL_INDEX)
        if(TOOL_INDEX EQUAL -1)
            message(FATAL_ERROR "Unsupported MSOT_EXCLUDE_TOOLS item: ${TOOL_NAME}. Supported tools: ${MSOT_VALID_TOOLS}")
        endif()
        list(FIND MSOT_EXCLUDED_TOOL_LIST "${TOOL_NAME}" EXISTING_TOOL_INDEX)
        if(EXISTING_TOOL_INDEX EQUAL -1)
            list(APPEND MSOT_EXCLUDED_TOOL_LIST "${TOOL_NAME}")
        endif()
    endforeach()
endif()

# 归一化后的字符串用于传给 parser，也写入配置依赖文件，保证排除项变化会重新触发打包。
string(JOIN "," MSOT_EXCLUDE_TOOLS_NORMALIZED ${MSOT_EXCLUDED_TOOL_LIST})
if(MSOT_EXCLUDE_TOOLS_NORMALIZED)
    message(STATUS "Exclude msOT sub-tools: ${MSOT_EXCLUDE_TOOLS_NORMALIZED}")
endif()

# msopprof 与 mssanitizer 复用同一份 LLVM 源码与编译参数，顶层只构建一次
# llvm-symbolizer；共享目标在子工具目标之前定义，使低并行度下优先调度，
# 避免子项目先占满 job slot 后等待共享 stamp 造成死锁。
set(MSOT_SHARED_LLVM_ENABLED FALSE)
set(MSOT_SHARED_LLVM_CONFIG "${CMAKE_CURRENT_BINARY_DIR}/msot_shared_llvm.cmake")
if(MSOT_TOOLCHAIN_ACTIVE)
    list(FIND MSOT_EXCLUDED_TOOL_LIST "msopprof" MSOT_MSOPPROF_EXCLUDED_INDEX)
    list(FIND MSOT_EXCLUDED_TOOL_LIST "mssanitizer" MSOT_MSSANITIZER_EXCLUDED_INDEX)
    if(MSOT_MSOPPROF_EXCLUDED_INDEX EQUAL -1 AND MSOT_MSSANITIZER_EXCLUDED_INDEX EQUAL -1)
        set(MSOT_LLVM_SRC "")
        if(EXISTS "${ROOT_DIR}/msopprof/thirdparty/llvm-project/llvm/CMakeLists.txt")
            set(MSOT_LLVM_SRC "${ROOT_DIR}/msopprof/thirdparty/llvm-project/llvm")
        elseif(EXISTS "${ROOT_DIR}/mssanitizer/thirdparty/llvm-project/llvm/CMakeLists.txt")
            set(MSOT_LLVM_SRC "${ROOT_DIR}/mssanitizer/thirdparty/llvm-project/llvm")
        endif()
        if(MSOT_LLVM_SRC)
            set(MSOT_SHARED_LLVM_ENABLED TRUE)
        endif()
    endif()
endif()
if(MSOT_SHARED_LLVM_ENABLED)
    include(ExternalProject)
    set(MSOT_SHARED_LLVM_BINARY_DIR "${CMAKE_CURRENT_BINARY_DIR}/shared_llvm_symbolizer")
    set(MSOT_SHARED_LLVM_SYMBOLIZER "${MSOT_SHARED_LLVM_BINARY_DIR}/bin/llvm-symbolizer")
    set(MSOT_SHARED_LLVM_CXX_FLAGS
        "-s -pie -Wl,-z,relro -Wl,-z,now -Wl,-z,noexecstack -Wall -fPIC -fPIE -fstack-protector-all -D_FORTIFY_SOURCE=2 -ftrapv -fstack-check")
    set(MSOT_SHARED_LLVM_STAMP_DIR
        "${CMAKE_CURRENT_BINARY_DIR}/msot_shared_llvm_symbolizer-stamp")
    set(MSOT_SHARED_LLVM_READY_STAMP
        "${MSOT_SHARED_LLVM_STAMP_DIR}/msot_shared_llvm_symbolizer-done")
    ExternalProject_Add(msot_shared_llvm_symbolizer
        SOURCE_DIR "${MSOT_LLVM_SRC}"
        BINARY_DIR "${MSOT_SHARED_LLVM_BINARY_DIR}"
        STAMP_DIR "${MSOT_SHARED_LLVM_STAMP_DIR}"
        CMAKE_ARGS
            -DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}
            -DCMAKE_BUILD_TYPE=Release
            -DLLVM_TARGETS_TO_BUILD=host
            -DLLVM_BUILD_TOOLS=NO
            -DLLVM_BUILD_LLVM_DYLIB=YES
            "-DCMAKE_CXX_FLAGS=${MSOT_SHARED_LLVM_CXX_FLAGS}"
            -DCMAKE_SKIP_RPATH=TRUE
            -DLLVM_ENABLE_ZSTD=OFF
            -DCMAKE_CXX_COMPILER_LAUNCHER=${CMAKE_CXX_COMPILER_LAUNCHER}
            -DCMAKE_C_COMPILER_LAUNCHER=${CMAKE_C_COMPILER_LAUNCHER}
            -DCMAKE_INSTALL_PREFIX=${CMAKE_INSTALL_PREFIX}
        BUILD_COMMAND $(MAKE) llvm-symbolizer
        INSTALL_COMMAND ""
    )
    # 供子项目读取共享产物路径和完成标记路径。
    file(WRITE "${MSOT_SHARED_LLVM_CONFIG}"
        "set(MSOT_SHARED_LLVM_SYMBOLIZER \"${MSOT_SHARED_LLVM_SYMBOLIZER}\")\n"
        "set(MSOT_SHARED_LLVM_READY_STAMP \"${MSOT_SHARED_LLVM_READY_STAMP}\")\n")
else()
    file(REMOVE "${MSOT_SHARED_LLVM_CONFIG}")
endif()

# 只 include 未排除的子工具模块。被排除模块不会创建对应 package_* target，
# 因而既不会构建，也不会作为 package_msot 的前置依赖。
set(MSOT_PACKAGE_TARGETS "")
foreach(TOOL_NAME IN LISTS MSOT_VALID_TOOLS)
    list(FIND MSOT_EXCLUDED_TOOL_LIST "${TOOL_NAME}" TOOL_INDEX)
    if(TOOL_INDEX EQUAL -1)
        include(cmake/module/${TOOL_NAME}.cmake)
        list(APPEND MSOT_PACKAGE_TARGETS package_${TOOL_NAME})
    else()
        message(STATUS "Skip msOT sub-tool target: ${TOOL_NAME}")
    endif()
endforeach()

# 回退路径：未启用共享 LLVM 构建时保留串行顺序，避免并发写入共享 LLVM 的 Git 钩子。
if(MSOT_NO_GIT AND TARGET package_msopprof AND TARGET package_mssanitizer AND NOT MSOT_SHARED_LLVM_ENABLED)
    add_dependencies(package_mssanitizer package_msopprof)
endif()

# 根据构建环境信息生成scene.info
string(TOLOWER "${CMAKE_SYSTEM_NAME}" SYSTEM)
set(ENV_INFO "os=${SYSTEM}\narch=${CMAKE_SYSTEM_PROCESSOR}")
file(WRITE "${CMAKE_INSTALL_PREFIX}/scene.info" "${ENV_INFO}")


# 读取version.info，并从中获取包名及版本信息
file(READ "${ROOT_DIR}/package/conf/version.info" FILE_CONTENT)
if(FILE_CONTENT MATCHES "\\[PACKAGE\\]([^\\[]+)")
    set(TMP_SECTION "${CMAKE_MATCH_1}")

    # 提取 name
    if(TMP_SECTION MATCHES "Name=([^\n]+)")
        string(STRIP "${CMAKE_MATCH_1}" NAME)
        message(STATUS "Name: ${NAME}")
    endif()

    # 提取 version
    if(TMP_SECTION MATCHES "Version=([^\\n]+)")
        string(STRIP "${CMAKE_MATCH_1}" PACKAGE_VERSION)
        message(STATUS "Version: ${PACKAGE_VERSION}")
    endif()
endif()

set(packageName "ascend-${NAME}_${PACKAGE_VERSION}_${CMAKE_SYSTEM_PROCESSOR}.run")
set(makeselfTool  ${ROOT_DIR}/thirdparty/makeself/makeself.sh)
set(makeselfHeader ${ROOT_DIR}/thirdparty/makeself/makeself-header.sh)
set(helpInfo ${ROOT_DIR}/package/conf/help.info)
set(installShell share/info/${NAME}/script/install.sh)
set(comments "ASCEND MINDSTUDIO SANITIZER RUN PACKAGE")
file(GLOB_RECURSE PACAKGE_SCRIPT_FILES ${ROOT_DIR}/package/**/*)

# 自定义命令的 DEPENDS 需要一个可跟踪文件；排除列表变化时更新该文件，
# 避免 CMake 认为 package.flag 已经是最新而复用上一次的总包内容。
set(MSOT_PACKAGE_CONFIG_FILE ${CMAKE_CURRENT_BINARY_DIR}/msot_package_config.txt)
file(WRITE "${MSOT_PACKAGE_CONFIG_FILE}" "MSOT_EXCLUDE_TOOLS=${MSOT_EXCLUDE_TOOLS_NORMALIZED}\n")

# parser 负责生成 filelist.csv 并复制总包内容；这里把同一份排除列表传进去，
# 让最终 run 包目录也跳过对应 whl/run 文件。
set(MSOT_PARSER_EXCLUDE_ARGS "")
if(MSOT_EXCLUDE_TOOLS_NORMALIZED)
    list(APPEND MSOT_PARSER_EXCLUDE_ARGS --exclude_tools ${MSOT_EXCLUDE_TOOLS_NORMALIZED})
endif()

file(GLOB_RECURSE MAKESELF_TAR_FILE_GLOB ${ROOT_DIR}/thirdparty/makeself/makeself-*.tar.gz)
file(GLOB_RECURSE MAKESELF_PATCH_FILE_GLOB ${ROOT_DIR}/thirdparty/makeself/makeself-*.patch)
list(GET MAKESELF_TAR_FILE_GLOB 0 MAKESELF_TAR_FILE)
list(GET MAKESELF_PATCH_FILE_GLOB 0 MAKESELF_PATCH_FILE)
message(STATUS "Use makeself tar file: ${MAKESELF_TAR_FILE}")
message(STATUS "Use makeself patch file: ${MAKESELF_PATCH_FILE}")

add_custom_command(
    OUTPUT ${makeselfTool} ${makeselfHeader}
    COMMENT "Extract makeself component from ${MAKESELF_TAR_FILE}"
    # 跳过最外层目录，直接将内容解压到当前目录
    COMMAND tar xf ${MAKESELF_TAR_FILE} --strip-components=1
    COMMAND patch -p1 -N -i ${MAKESELF_PATCH_FILE}
    # 应用补丁后 makeself.sh 的时间戳可能未更新，此处需要手动更新一下，
    # 保证 makeself 解压流程完成后重新触发打包
    COMMAND touch ${makeselfTool} ${makeselfHeader}
    DEPENDS ${MAKESELF_TAR_FILE} ${MAKESELF_PATCH_FILE}
    WORKING_DIRECTORY ${ROOT_DIR}/thirdparty/makeself/
)

# 解析打包配置文件filelist.xml，并完成打包
add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/package.flag
    COMMAND ${CMAKE_COMMAND} -E copy "${ROOT_DIR}/package/conf/version.info" ${CMAKE_INSTALL_PREFIX}
    # 清理总包 staging 目录，防止前一次构建留下的已排除子包被 makeself 再次打入 run 包。
    COMMAND ${CMAKE_COMMAND} -E remove_directory ${CMAKE_INSTALL_PREFIX}/${NAME}
    COMMAND cd ${ROOT_DIR}/package/script/ && ${PYTHON} parser.py -x ${ROOT_DIR}/package/conf/filelist.xml
            --delivery_path ${CMAKE_INSTALL_PREFIX} -o ${CMAKE_SYSTEM_PROCESSOR} ${MSOT_PARSER_EXCLUDE_ARGS}
    COMMAND cd ${CMAKE_INSTALL_PREFIX} && ${makeselfTool} --header ${makeselfHeader} --help-header ${helpInfo} --pigz
            --complevel 4 --nocrc --nomd5 --sha256 --chown --tar-quietly --tar-format posix ${NAME} ${packageName} ${comments} ${installShell}
    COMMAND touch ${CMAKE_CURRENT_BINARY_DIR}/package.flag
    COMMAND chmod 750 ${CMAKE_INSTALL_PREFIX}/*.run
    # package.flag 依赖未排除子工具 target，确保保留的子包产物先生成，再执行总包打包。
    DEPENDS ${MSOT_PACKAGE_TARGETS} ${PACAKGE_SCRIPT_FILES} ${ROOT_DIR}/package/conf/version.info
            ${MSOT_PACKAGE_CONFIG_FILE} ${makeselfTool} ${makeselfHeader}
    WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}
)
# ALL 目标也只挂未排除子工具，避免 excluded 子工具在默认 make 中被构建。
set(MSOT_PACKAGE_DEPENDS ${MSOT_PACKAGE_TARGETS} ${CMAKE_CURRENT_BINARY_DIR}/package.flag)
if(MSOT_SHARED_LLVM_ENABLED)
    list(INSERT MSOT_PACKAGE_DEPENDS 0 msot_shared_llvm_symbolizer)
endif()
add_custom_target(package_msot ALL DEPENDS ${MSOT_PACKAGE_DEPENDS})
