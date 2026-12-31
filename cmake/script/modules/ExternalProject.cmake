# -------------------------------------------------------------------------
# This file is part of the MindStudio project.
# Copyright (c) 2026 Huawei Technologies Co.,Ltd.
#
# MindStudio is licensed under Mulan PSL v2.
# -------------------------------------------------------------------------
# 通过 CMAKE_MODULE_PATH 优先级覆盖 ExternalProject 模块：保留原模块行为，
# 将 llvm_build 替换为复用共享 llvm-symbolizer 的自定义目标。

include_guard(GLOBAL)

include("${CMAKE_ROOT}/Modules/ExternalProject.cmake")

set(_MSOT_WAIT_SHARED_FILE_SCRIPT
    "${CMAKE_CURRENT_LIST_DIR}/../wait_for_shared_file.sh")

# 仅包装 msopprof/mssanitizer：其他子项目（如 msdebug）的 ExternalProject 参数
# 可能包含空字符串（例如 INSTALL_COMMAND ""），经包装函数转发容易丢失空参数。
get_filename_component(_msot_source_name "${CMAKE_SOURCE_DIR}" NAME)
if(DEFINED MSOT_SHARED_LLVM_SYMBOLIZER
        AND ("${_msot_source_name}" STREQUAL "msopprof" OR "${_msot_source_name}" STREQUAL "mssanitizer"))
    function(ExternalProject_Add name)
        if("${name}" STREQUAL "llvm_build")
            cmake_parse_arguments(PARSE_ARGV 1 _msot_ep "" "BINARY_DIR" "")
            if(_msot_ep_BINARY_DIR)
                add_custom_target(llvm_build ALL
                    COMMAND "${_MSOT_WAIT_SHARED_FILE_SCRIPT}"
                        "${MSOT_SHARED_LLVM_SYMBOLIZER}"
                        "${_msot_ep_BINARY_DIR}/bin/llvm-symbolizer"
                        "${MSOT_SHARED_LLVM_READY_STAMP}"
                    COMMENT "Use shared llvm-symbolizer: ${MSOT_SHARED_LLVM_SYMBOLIZER}"
                )
                return()
            endif()
        endif()
        _ExternalProject_Add(${ARGV})
    endfunction()
endif()
