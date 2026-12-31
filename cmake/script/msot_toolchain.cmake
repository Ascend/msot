# -------------------------------------------------------------------------
# This file is part of the MindStudio project.
# Copyright (c) 2026 Huawei Technologies Co.,Ltd.
#
# MindStudio is licensed under Mulan PSL v2.
# -------------------------------------------------------------------------
# build.py 注入的统一工具链入口：在 CMake 配置阶段早期设置构建优化所需变量。
# 适用于 msot 顶层以及由其拉起的各子工具 CMake 配置。

set(MSOT_TOOLCHAIN_ACTIVE TRUE CACHE INTERNAL "msOT build optimization toolchain active")

# 优先加载仓库内置的 ExternalProject 包装模块，用于子项目复用共享 llvm-symbolizer。
list(PREPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_LIST_DIR}/modules")

# 统一 Release 优化等级为 -O2：在保持发布产物优化效果的同时减少 -O3
# 在模板密集代码上的编译开销。
foreach(_MSOT_LANG IN ITEMS C CXX)
    set(CMAKE_${_MSOT_LANG}_FLAGS_RELEASE_INIT "-O2 -DNDEBUG" CACHE STRING "" FORCE)
    set(CMAKE_${_MSOT_LANG}_FLAGS_RELEASE "-O2 -DNDEBUG" CACHE STRING "" FORCE)
endforeach()

# 读取顶层生成的共享配置，加载共享 llvm-symbolizer 路径和 stamp 路径。
if(DEFINED ENV{MSOT_TOP_BUILD_DIR})
    set(_msot_shared_config "$ENV{MSOT_TOP_BUILD_DIR}/msot_shared_llvm.cmake")
    if(EXISTS "${_msot_shared_config}")
        include("${_msot_shared_config}")
    endif()
endif()
