#!/bin/bash
# Copyright (c) 2026 Huawei Technologies Co., Ltd.
# MindStudio is licensed under Mulan PSL v2.
# You can use this software according to the terms and conditions of the Mulan PSL v2.
# You may obtain a copy of Mulan PSL v2 at:
#          http://license.coscl.org.cn/MulanPSL2
# THIS SOFTWARE IS PROVIDED ON AN "AS IS" BASIS, WITHOUT WARRANTIES OF ANY KIND,
# EITHER EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO NON-INFRINGEMENT,
# MERCHANTABILITY OR FIT FOR A PARTICULAR PURPOSE.
# See the Mulan PSL v2 for more details.
set -euo pipefail
script_path=${BASH_SOURCE[0]}
script_dir=${script_path%/*}
[[ "$script_dir" != "$script_path" ]] || script_dir=.
script_dir=$(cd -- "$script_dir" && pwd -P)
if ! command -v python3 >/dev/null 2>&1; then
    echo "[FAIL] Python 3 is required; prepare the documented CANN environment first." >&2
    exit 1
fi
exec python3 -B "$script_dir/_helpers.py" prepare-add-demo "$@"
