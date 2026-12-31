#!/bin/sh
# -------------------------------------------------------------------------
# This file is part of the MindStudio project.
# Copyright (c) 2026 Huawei Technologies Co.,Ltd.
#
# MindStudio is licensed under Mulan PSL v2.
# -------------------------------------------------------------------------
# 等待顶层共享构建产物就绪后复制到子项目期望路径。
#
# 设计原因：
# 1. 顶层与 msopprof/mssanitizer 内层是相互独立的 CMake build tree，
#    CMake target 依赖无法跨 build tree 建立；若在顶层直接 add_dependencies，
#    会迫使共享 LLVM 完全构建完成后才能启动子项目，失去并行编译重叠。
# 2. 使用 ExternalProject 的 -done stamp 作为完成信号，不能只判断二进制存在：
#    增量构建时旧产物可能已存在，在重新构建完成前复制可能拿到旧文件或未完成文件。
# 3. stamp 就绪后再复制，仅阻塞 llvm_build 目标本身，其余编译目标仍可与共享构建并行。

src="$1"
dst="$2"
stamp="${3:-}"
# 默认 7200 秒以覆盖低核环境；设置为 0 表示不超时。
timeout="${MSOT_SHARED_FILE_TIMEOUT:-7200}"
case "$timeout" in
    ''|*[!0-9]*)
        echo "Invalid MSOT_SHARED_FILE_TIMEOUT: $timeout" >&2
        exit 1
        ;;
esac
start=$(date +%s)

while [ ! -s "$src" ] || { [ -n "$stamp" ] && [ ! -f "$stamp" ]; }; do
    now=$(date +%s)
    if [ "$timeout" -gt 0 ] && [ $((now - start)) -ge "$timeout" ]; then
        echo "Timeout waiting for shared artifact: $src (stamp: $stamp)" >&2
        exit 1
    fi
    sleep 0.5
done

mkdir -p "$(dirname "$dst")"
cp -f "$src" "$dst"
chmod 755 "$dst"
