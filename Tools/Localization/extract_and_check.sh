#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build/localization-audit
swiftc -emit-module Spira/Localization/L10n.swift Spira/Domain/Support/AppLanguageMode.swift \
  -module-name L10n -emit-module-path .build/localization-audit/L10n.swiftmodule \
  -emit-localized-strings -emit-localized-strings-path .build/localization-audit
python3 Tools/Localization/check.py --extraction .build/localization-audit/L10n.stringsdata
