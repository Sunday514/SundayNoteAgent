#!/usr/bin/env bash
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_ROOT="$(mktemp -d)"
export XDG_CONFIG_HOME="$TMP_ROOT/config"
trap 'rm -rf "$TMP_ROOT"' EXIT

fail() {
  echo "install fixture failed: $*" >&2
  exit 1
}

assert_file_contains() {
  grep -Fq -- "$2" "$1" || fail "$1 does not contain: $2"
}

assert_output_contains() {
  grep -Fq -- "$2" <<< "$1" || fail "installer output does not contain: $2"
}

assert_same_file() {
  cmp -s -- "$1" "$2" || fail "files differ: $1 -> $2"
}

assert_source_tree_exported() {
  local source_dir="$1"
  local target_dir="$2"
  local source_file
  local relative_path

  while IFS= read -r -d '' source_file; do
    relative_path="${source_file#"$source_dir/"}"
    test -f "$target_dir/$relative_path" || fail "missing exported file: $target_dir/$relative_path"
    assert_same_file "$source_file" "$target_dir/$relative_path"
  done < <(find "$source_dir" -type f ! -path '*/__pycache__/*' ! -name '*.pyc' ! -name '*.pyo' -print0)
  test -z "$(find "$target_dir" -name __pycache__ -o -name '*.pyc' -o -name '*.pyo')" || fail "bytecode exported"
}

make_command_path() {
  local target="$1"
  shift
  local command_name

  mkdir -p "$target"
  for command_name in "$@"; do
    ln -s "$(command -v "$command_name")" "$target/$command_name"
  done
}

shell_only_path="$TMP_ROOT/shell-only-bin"
make_command_path "$shell_only_path" bash cat chmod cp dirname grep mkdir mktemp rm tail touch python3

vault="$TMP_ROOT/vault"
mkdir -p "$vault/SundayNoteAgent"

install_output="$(PATH="$shell_only_path" "$shell_only_path/bash" "$ROOT/install/install.sh" --vault-root "$vault")"

test -f "$vault/AGENTS.md" || fail "new vault is missing AGENTS.md"
test -f "$vault/个人记录/个人上下文.md" || fail "new vault is missing root personal context"
test -f "$vault/个人模板/每日记录.md" || fail "new vault is missing Daily template"
test ! -e "$vault/.agents/skills/paper-summarizer" || fail "optional skill was installed without opt-in"
test ! -e "$vault/.obsidian/community-plugins.json" || fail "installer created a community plugin baseline"
test ! -e "$vault/.obsidian/plugins/calendar/data.json" || fail "installer configured missing Calendar"
test ! -e "$vault/.obsidian/plugins/quickadd/data.json" || fail "installer configured missing QuickAdd"
assert_output_contains "$install_output" "可选工作流未配置：Calendar Weekly 创建"
assert_output_contains "$install_output" "可选工作流未配置：QuickAdd Routine 自动化"
assert_output_contains "$install_output" "安装期间应关闭 Obsidian"
assert_file_contains "$vault/首页.md" "[[个人记录/每周]]"
assert_file_contains "$vault/首页.md" "[[个人项目]]"
assert_file_contains "$vault/首页.md" "[[知识库]]"
for required_dir in \
  .import_files \
  知识库 \
  个人写作 \
  个人模板 \
  工作资料 \
  个人资料 \
  工作记录/每日 \
  个人记录/每日 \
  工作记录/每周 \
  个人记录/每周 \
  工作记录/每月 \
  个人记录/每月 \
  工作项目 \
  个人项目; do
  test -d "$vault/$required_dir" || fail "new vault is missing fixed directory: $required_dir"
done
assert_file_contains "$vault/.stignore" "/SundayNoteAgent"
assert_file_contains "$vault/.stignore" '.import_files'
assert_file_contains "$vault/.stignore" '// 其余全部忽略'
{ cat "$ROOT/install/scaffold/AGENTS.md"; printf '\n'; cat "$ROOT/install/scaffold/personal.md"; } > "$TMP_ROOT/personal-agents.md"
assert_same_file "$TMP_ROOT/personal-agents.md" "$vault/AGENTS.md"
assert_same_file "$ROOT/install/scaffold/个人上下文.md" "$vault/个人记录/个人上下文.md"

assert_same_file "$ROOT/templates/每周记录.md" "$vault/个人模板/每周记录.md"
assert_file_contains "$vault/个人模板/每周记录.md" "value-week={{title}}"
assert_file_contains "$vault/个人模板/每周记录.md" "## 计划"
assert_same_file "$ROOT/templates/每月记录.md" "$vault/个人模板/每月记录.md"
assert_file_contains "$vault/个人模板/每月记录.md" "value-month={{title}}"
assert_file_contains "$vault/个人模板/每月记录.md" "## 记录"
assert_source_tree_exported "$ROOT/skills/sunday-note-ingest" "$vault/.agents/skills/sunday-note-ingest"
assert_source_tree_exported "$ROOT/skills/sunday-note-project" "$vault/.agents/skills/sunday-note-project"
assert_source_tree_exported "$ROOT/skills/sunday-note-lint" "$vault/.agents/skills/sunday-note-lint"
assert_source_tree_exported "$ROOT/skills/sunday-note-query" "$vault/.agents/skills/sunday-note-query"
[ ! -f "$vault/.agents/skills/sunday-note-context/SKILL.md" ] || fail "retired Context skill exported"

integrated="$TMP_ROOT/integrated"
mkdir -p \
  "$integrated/SundayNoteAgent/automation/quickadd" \
  "$integrated/.obsidian/plugins/calendar" \
  "$integrated/.obsidian/plugins/quickadd"
cp "$ROOT/automation/quickadd/rollup.js" "$integrated/SundayNoteAgent/automation/quickadd/rollup.js"
cat > "$integrated/.obsidian/community-plugins.json" <<'EOF'
[
  "calendar",
  "quickadd",
  "unrelated-plugin"
]
EOF
printf '%s\n' '{"id":"calendar"}' > "$integrated/.obsidian/plugins/calendar/manifest.json"
printf '%s\n' '{"id":"quickadd"}' > "$integrated/.obsidian/plugins/quickadd/manifest.json"
cat > "$integrated/.obsidian/plugins/calendar/data.json" <<'EOF'
{
  "weekStart": "sunday",
  "showWeeklyNote": false,
  "weeklyNoteFormat": "old-format",
  "weeklyNoteTemplate": "自定义模板/旧模板.md",
  "weeklyNoteFolder": "旧周记"
}
EOF
cat > "$integrated/.obsidian/plugins/quickadd/data.json" <<'EOF'
{
  "choices": [
    {
      "id": "custom-choice",
      "name": "用户 choice",
      "type": "Template"
    },
    {
      "id": "sunday-note-rollup-week",
      "name": "过期周统计",
      "type": "Macro"
    },
    {
      "id": "sunday-note-rollup-month-pack",
      "name": "刷新每月统计",
      "type": "Macro"
    },
    {
      "id": "sunday-note-create-daily",
      "name": "创建每日记录",
      "type": "Macro",
      "macro": {"commands": [{"path": "SundayNoteTools/quickadd/create_daily.js"}]}
    },
    {
      "id": "custom-weekly",
      "name": "打开本周记录",
      "type": "Capture",
      "captureTo": "用户周记.md"
    }
  ],
  "localSetting": "preserve-me"
}
EOF

printf '%s\n' '{"daily-notes":true}' > "$integrated/.obsidian/core-plugins.json"
printf '%s\n' '{"autorun":true,"folder":"old-daily"}' > "$integrated/.obsidian/daily-notes.json"
cp "$integrated/.obsidian/community-plugins.json" "$TMP_ROOT/community-plugins.before.json"
quickadd_data="$integrated/.obsidian/plugins/quickadd/data.json"
cp "$quickadd_data" "$TMP_ROOT/quickadd.before.json"
mkdir -p "$integrated/SundayNoteTools/quickadd"
printf '%s\n' '// old daily script' > "$integrated/SundayNoteTools/quickadd/create_daily.js"
printf '%s\n' '["calendar","unrelated-plugin"]' > "$integrated/.obsidian/community-plugins.json"
disabled_output="$(bash "$ROOT/install/install.sh" --vault-root "$integrated")"
assert_output_contains "$disabled_output" "可选工作流未配置：QuickAdd Routine 自动化"
assert_same_file "$TMP_ROOT/quickadd.before.json" "$quickadd_data"
assert_same_file "$ROOT/automation/quickadd/create_daily.js" "$integrated/SundayNoteTools/quickadd/create_daily.js"
cp "$TMP_ROOT/community-plugins.before.json" "$integrated/.obsidian/community-plugins.json"

python3_only_path="$TMP_ROOT/python3-only-bin"
make_command_path "$python3_only_path" bash cat chmod cp dirname grep mkdir mktemp python3 rm tail touch
test ! -e "$python3_only_path/python" || fail "python3-only fixture unexpectedly exposes python"
integration_output="$(PATH="$python3_only_path" "$python3_only_path/bash" "$ROOT/install/install.sh" --vault-root "$integrated")"
assert_output_contains "$integration_output" "已配置可选工作流：Calendar Weekly 创建。"
assert_output_contains "$integration_output" "已配置可选工作流：QuickAdd Routine 自动化。"
assert_output_contains "$integration_output" "QuickAdd 同名冲突：保留用户入口「打开本周记录」，跳过托管入口。"
assert_same_file "$TMP_ROOT/community-plugins.before.json" "$integrated/.obsidian/community-plugins.json"

assert_file_contains "$integrated/.obsidian/daily-notes.json" '"folder": "个人记录/每日"'
assert_file_contains "$integrated/.obsidian/daily-notes.json" '"autorun": true'
test ! -e "$integrated/assets/figures" || fail "installer recreated an unpartitioned asset directory"
calendar_data="$integrated/.obsidian/plugins/calendar/data.json"
assert_file_contains "$calendar_data" '"weekStart": "sunday"'
assert_file_contains "$calendar_data" '"showWeeklyNote": true'
assert_file_contains "$calendar_data" '"weeklyNoteFormat": "gggg-[W]ww"'
assert_file_contains "$calendar_data" '"weeklyNoteTemplate": "个人模板/每周记录.md"'
assert_file_contains "$calendar_data" '"weeklyNoteFolder": "个人记录/每周"'

assert_file_contains "$quickadd_data" '"id": "custom-choice"'
assert_file_contains "$quickadd_data" '"localSetting": "preserve-me"'
assert_file_contains "$quickadd_data" '"name": "统计本周打卡"'
assert_file_contains "$quickadd_data" '"name": "刷新每月统计"'
assert_file_contains "$quickadd_data" '"path": "SundayNoteTools/quickadd/rollup.js"'
assert_same_file "$ROOT/automation/quickadd/rollup.js" "$integrated/SundayNoteTools/quickadd/rollup.js"
if grep -Fq -- '过期' "$quickadd_data"; then
  fail "installer preserved a stale managed QuickAdd choice"
fi
python -c '
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
ids = [choice.get("id") for choice in data["choices"]]
names = [choice.get("name") for choice in data["choices"]]
expected = {
    "sunday-note-rollup-week",
    "sunday-note-rollup-month",
    "sunday-note-create-daily",
    "sunday-note-create-monthly",
    "sunday-note-create-diary",
}
assert all(ids.count(choice_id) == 1 for choice_id in expected)
assert "sunday-note-rollup-month-pack" not in ids
assert "sunday-note-create-weekly" not in ids
assert names.count("打开本周记录") == 1
assert next(choice for choice in data["choices"] if choice["id"] == "custom-weekly") == {
    "id": "custom-weekly", "name": "打开本周记录", "type": "Capture", "captureTo": "用户周记.md",
}
assert names.count("统计本周打卡") == 1
assert names.count("刷新每月统计") == 1
assert "custom-choice" in ids
' "$quickadd_data" || fail "managed choices were duplicated or a parent choice was removed"
test "$(grep -Fc -- '"path": "SundayNoteTools/quickadd/rollup.js"' "$quickadd_data")" -eq 2 || fail "QuickAdd choices do not use the managed scripts"

cp "$calendar_data" "$TMP_ROOT/calendar.after-first.json"
cp "$quickadd_data" "$TMP_ROOT/quickadd.after-first.json"
bash "$ROOT/install/install.sh" --vault-root "$integrated" >/dev/null
assert_same_file "$TMP_ROOT/calendar.after-first.json" "$calendar_data"
assert_same_file "$TMP_ROOT/quickadd.after-first.json" "$quickadd_data"
assert_same_file "$TMP_ROOT/community-plugins.before.json" "$integrated/.obsidian/community-plugins.json"

preserved="$TMP_ROOT/preserved"
mkdir -p \
  "$preserved/SundayNoteAgent" \
  "$preserved/个人模板" \
  "$preserved/.obsidian/plugins/calendar" \
  "$preserved/.obsidian/plugins/quickadd"
printf '%s\n' 'custom daily' > "$preserved/个人模板/日记录模板.md"
printf '%s\n' 'custom weekly' > "$preserved/个人模板/周记录模板.md"
printf '%s\n' 'custom monthly' > "$preserved/个人模板/月记录模板.md"
cat > "$preserved/.obsidian/community-plugins.json" <<'EOF'
[
  "calendar",
  "quickadd"
]
EOF
printf '%s\n' '{"id":"calendar"}' > "$preserved/.obsidian/plugins/calendar/manifest.json"
printf '%s\n' '{"id":"quickadd"}' > "$preserved/.obsidian/plugins/quickadd/manifest.json"
cat > "$preserved/.obsidian/plugins/calendar/data.json" <<'EOF'
{
  "showWeeklyNote": true,
  "weeklyNoteFormat": "YYYY-[W]WW",
  "weeklyNoteTemplate": "个人模板/周记录模板.md",
  "weeklyNoteFolder": "自定义旧周记"
}
EOF
printf '%s\n' '{"choices":[]}' > "$preserved/.obsidian/plugins/quickadd/data.json"
cp -R "$preserved/个人模板" "$TMP_ROOT/preserved-templates.before"
cp "$preserved/.obsidian/plugins/calendar/data.json" "$TMP_ROOT/preserved-calendar.before.json"

preserve_output="$(bash "$ROOT/install/install.sh" --vault-root "$preserved" --routine-templates preserve)"
assert_output_contains "$preserve_output" "已保留父 vault 的 Routine 模板与 Calendar 模板设置。"
assert_same_file "$TMP_ROOT/preserved-templates.before/日记录模板.md" "$preserved/个人模板/日记录模板.md"
assert_same_file "$TMP_ROOT/preserved-templates.before/周记录模板.md" "$preserved/个人模板/周记录模板.md"
assert_same_file "$TMP_ROOT/preserved-templates.before/月记录模板.md" "$preserved/个人模板/月记录模板.md"
test ! -e "$preserved/个人模板/每日记录.md" || fail "preserve mode created a Daily template"
test ! -e "$preserved/个人模板/每周记录.md" || fail "preserve mode created a Weekly template"
test ! -e "$preserved/个人模板/每月记录.md" || fail "preserve mode created a monthly template"
python3 - "$TMP_ROOT/preserved-calendar.before.json" "$preserved/.obsidian/plugins/calendar/data.json" <<'PY'
import json, sys
before, after = (json.load(open(p)) for p in sys.argv[1:])
before['weeklyNoteFolder'] = '个人记录/每周'
assert before == after
PY
assert_file_contains "$preserved/.obsidian/plugins/quickadd/data.json" '"name": "统计本周打卡"'

symlink_vault="$TMP_ROOT/symlink-vault"
outside_calendar="$TMP_ROOT/outside-calendar.json"
mkdir -p "$symlink_vault/SundayNoteAgent" "$symlink_vault/.obsidian/plugins/calendar"
printf '%s\n' '["calendar"]' > "$symlink_vault/.obsidian/community-plugins.json"
printf '%s\n' '{"id":"calendar"}' > "$symlink_vault/.obsidian/plugins/calendar/manifest.json"
printf '%s\n' '{"outside":"unchanged"}' > "$outside_calendar"
ln -s "$outside_calendar" "$symlink_vault/.obsidian/plugins/calendar/data.json"
symlink_output="$(bash "$ROOT/install/install.sh" --vault-root "$symlink_vault" 2>&1)"
assert_output_contains "$symlink_output" "可选集成配置失败；核心安装已完成"
test -f "$symlink_vault/AGENTS.md" || fail "optional integration failure blocked core installation"
assert_output_contains "$symlink_output" "拒绝写入符号链接"
assert_file_contains "$outside_calendar" '"outside":"unchanged"'

cat > "$vault/知识库/集成测试.md" <<'EOF'
---
last_updated: 2026-07-13
update_count: 1
last_queried: ""
query_count: 0
sources: ["[[工作资料/集成来源]]"]
topic: "集成测试"
keywords: ["唯一集成词"]
---

# 集成测试

唯一集成词。

[[工作资料/集成来源]]
[[个人记录/每日/2026-07-13]]
EOF
cat > "$vault/知识库/索引.md" <<'EOF'
---
last_updated: 2026-07-13
update_count: 1
last_queried: ""
query_count: 0
sources: []
topic: "索引"
keywords: ["索引"]
---

[[集成测试]]
EOF
printf '%s\n' "# 集成来源" > "$vault/工作资料/集成来源.md"
printf '%s\n' "唯一集成词只应作为直接来源读取。" > "$vault/个人记录/每日/2026-07-13.md"

printf '%s\n' "local template" > "$vault/个人模板/每日记录.md"
printf '%s\n' "stale managed rule" > "$vault/AGENTS.md"
printf '%s\n' "personal context sentinel" >> "$vault/个人记录/个人上下文.md"
printf '%s\n' "extra skill file" > "$vault/.agents/skills/sunday-note-query/local.md"
mkdir -p "$vault/.agents/skills/sunday-note-query/scripts" "$vault/.agents/skills/sunday-note-lint/scripts"
printf '%s\n' "old query updater" > "$vault/.agents/skills/sunday-note-query/scripts/update_query_header.py"
printf '%s\n' "old header checker" > "$vault/.agents/skills/sunday-note-lint/scripts/lint_headers.py"
printf '%s\n' "local query helper" > "$vault/.agents/skills/sunday-note-query/scripts/local.py"
printf '%s\n' "local ignore" > "$vault/.stignore"

snapshot="$TMP_ROOT/local-content"
mkdir -p "$snapshot"
cp "$vault/个人模板/每日记录.md" "$snapshot/template"
cp "$vault/工作资料/集成来源.md" "$snapshot/raw"
cp "$vault/个人记录/每日/2026-07-13.md" "$snapshot/routine"
cp "$vault/知识库/集成测试.md" "$snapshot/wiki"
cp "$vault/个人记录/个人上下文.md" "$snapshot/personal-context"

assert_local_content_unchanged() {
  assert_same_file "$snapshot/template" "$vault/个人模板/每日记录.md"
  assert_same_file "$snapshot/raw" "$vault/工作资料/集成来源.md"
  assert_same_file "$snapshot/routine" "$vault/个人记录/每日/2026-07-13.md"
  assert_same_file "$snapshot/wiki" "$vault/知识库/集成测试.md"
  assert_same_file "$snapshot/personal-context" "$vault/个人记录/个人上下文.md"
}

mkdir -p "$vault/.agents/skills/sunday-note-context/assets"
printf '%s\n' 'retired skill' > "$vault/.agents/skills/sunday-note-context/SKILL.md"
printf '%s\n' 'retired template' > "$vault/.agents/skills/sunday-note-context/assets/个人上下文.md"
printf '%s\n' 'user attachment' > "$vault/.agents/skills/sunday-note-context/local.md"
bash "$ROOT/install/install.sh" --vault-root "$vault" --with-paper-summarizer >/dev/null
test ! -f "$vault/.agents/skills/sunday-note-context/SKILL.md" || fail "retired skill remains"
test ! -f "$vault/.agents/skills/sunday-note-context/assets/个人上下文.md" || fail "retired asset remains"
assert_file_contains "$vault/.agents/skills/sunday-note-context/local.md" 'user attachment'

assert_file_contains "$vault/AGENTS.md" "Agent"
assert_file_contains "$vault/个人模板/每日记录.md" "local template"
assert_file_contains "$vault/.agents/skills/sunday-note-query/local.md" "extra skill file"
test ! -e "$vault/.agents/skills/sunday-note-query/scripts/update_query_header.py" || fail "obsolete query updater remains"
test ! -e "$vault/.agents/skills/sunday-note-lint/scripts/lint_headers.py" || fail "obsolete header checker remains"
assert_file_contains "$vault/.agents/skills/sunday-note-query/scripts/local.py" "local query helper"
assert_file_contains "$vault/.stignore" "local ignore"
assert_file_contains "$vault/.stignore" "/SundayNoteAgent"
assert_file_contains "$vault/.stignore" '.import_files'
test -f "$vault/.agents/skills/paper-summarizer/SKILL.md" || fail "optional skill was not installed"
assert_local_content_unchanged
assert_source_tree_exported "$ROOT/skills/sunday-note-ingest" "$vault/.agents/skills/sunday-note-ingest"
assert_source_tree_exported "$ROOT/skills/sunday-note-lint" "$vault/.agents/skills/sunday-note-lint"
assert_source_tree_exported "$ROOT/skills/sunday-note-query" "$vault/.agents/skills/sunday-note-query"
[ ! -f "$vault/.agents/skills/sunday-note-context/SKILL.md" ] || fail "retired Context skill exported"
assert_source_tree_exported "$ROOT/skills/paper-summarizer" "$vault/.agents/skills/paper-summarizer"
assert_same_file "$ROOT/templates/每周记录.md" "$vault/个人模板/每周记录.md"
assert_same_file "$ROOT/templates/每月记录.md" "$vault/个人模板/每月记录.md"

printf '%s\n' \
  '' \
  '## 个性化响应' \
  'prompt paragraph sentinel' \
  '' \
  '仅在当前任务需要进一步了解个人长期项目、取舍或表达偏好时，再读取：' \
  '- [[个人上下文]]' >> "$vault/AGENTS.md"
bash "$ROOT/install/install.sh" --vault-root "$vault" >/dev/null
assert_file_contains "$vault/AGENTS.md" "prompt paragraph sentinel"
test "$(grep -Fxc -- "prompt paragraph sentinel" "$vault/AGENTS.md")" -eq 1 || fail "personal prompt sentinel was duplicated"
test "$(grep -Fxc -- "## 个性化响应" "$vault/AGENTS.md")" -eq 1 || fail "personal prompt heading was duplicated"
assert_local_content_unchanged

crlf_vault="$TMP_ROOT/crlf-vault"
mkdir -p "$crlf_vault/SundayNoteAgent"
printf '%s\r\n' '## 个性化响应' '' 'CRLF personal sentinel' '- [[个人上下文]]' > "$TMP_ROOT/personal-crlf"
cp "$TMP_ROOT/personal-crlf" "$crlf_vault/AGENTS.md"
for attempt in 1 2; do
  bash "$ROOT/install/install.sh" --vault-root "$crlf_vault" >/dev/null
  python - "$crlf_vault/AGENTS.md" "$TMP_ROOT/personal-crlf" <<'PY'
import sys
from pathlib import Path
actual = Path(sys.argv[1]).read_bytes()
personal = Path(sys.argv[2]).read_bytes()
assert actual.endswith(personal), "CRLF personal section changed"
assert actual.count(personal) == 1, "CRLF personal section duplicated"
PY
done
printf '%s\n' '## 个性化响应' >> "$crlf_vault/AGENTS.md"
cp "$crlf_vault/AGENTS.md" "$TMP_ROOT/duplicate-personal"
if bash "$ROOT/install/install.sh" --vault-root "$crlf_vault" >"$TMP_ROOT/duplicate.out" 2>&1; then
  fail "mixed-newline duplicate personal headings did not stop installation"
fi
assert_same_file "$TMP_ROOT/duplicate-personal" "$crlf_vault/AGENTS.md"

printf '%s\n' "stale optional skill" > "$vault/.agents/skills/paper-summarizer/SKILL.md"
paper_legacy_files=(
  scripts/write_summary_status.py assets/embodied_ai_terminology.json
  scripts/docling_parser.py scripts/prepare_paper_summary.py
  scripts/validate_summary.py assets/summary_template.json
)
mkdir -p "$vault/.agents/skills/paper-summarizer/scripts" "$vault/.agents/skills/paper-summarizer/assets"
for file in "${paper_legacy_files[@]}"; do
  printf '%s\n' 'obsolete paper resource' > "$vault/.agents/skills/paper-summarizer/$file"
done
printf '%s\n' "local paper extension" > "$vault/.agents/skills/paper-summarizer/local.md"
printf '%s\n' "local helper" > "$vault/.agents/skills/paper-summarizer/scripts/local.py"
mkdir -p "$vault/.import_files/old-paper/_work"
printf '%s\n' "existing parse" > "$vault/.import_files/old-paper/_work/parsed.md"
bash "$ROOT/install/install.sh" --vault-root "$vault" >/dev/null
if grep -Fq "stale optional skill" "$vault/.agents/skills/paper-summarizer/SKILL.md"; then
  fail "enabled optional skill was not refreshed"
fi
for file in "${paper_legacy_files[@]}"; do
  test ! -e "$vault/.agents/skills/paper-summarizer/$file" || fail "obsolete paper resource was not removed: $file"
done
assert_file_contains "$vault/.agents/skills/paper-summarizer/local.md" "local paper extension"
assert_file_contains "$vault/.agents/skills/paper-summarizer/scripts/local.py" "local helper"
assert_file_contains "$vault/.import_files/old-paper/_work/parsed.md" "existing parse"
assert_local_content_unchanged
assert_source_tree_exported "$ROOT/skills/paper-summarizer" "$vault/.agents/skills/paper-summarizer"
assert_same_file "$ROOT/templates/每周记录.md" "$vault/个人模板/每周记录.md"
assert_same_file "$ROOT/templates/每月记录.md" "$vault/个人模板/每月记录.md"
while IFS= read -r pattern || [ -n "$pattern" ]; do
  case "$pattern" in ''|\#*|//*) continue ;; esac
  test "$(grep -Fxc -- "$pattern" "$vault/.stignore")" -eq 1 || fail "Syncthing rule missing or duplicated: $pattern"
done < "$ROOT/install/scaffold/.stignore"

stignore_conflict="$TMP_ROOT/stignore-conflict"
mkdir -p "$stignore_conflict/SundayNoteAgent" "$stignore_conflict/.stignore"
if bash "$ROOT/install/install.sh" --vault-root "$stignore_conflict" >"$TMP_ROOT/stignore-conflict.out" 2>&1; then
  fail "directory at .stignore did not stop installation"
fi
assert_file_contains "$TMP_ROOT/stignore-conflict.out" "$stignore_conflict/.stignore"

work="$TMP_ROOT/work"
mkdir -p "$work/SundayNoteAgent" "$work/.obsidian/plugins/calendar" "$work/.obsidian/plugins/quickadd"
printf '%s\n' '["calendar","quickadd"]' > "$work/.obsidian/community-plugins.json"
printf '%s\n' '{"id":"calendar"}' > "$work/.obsidian/plugins/calendar/manifest.json"
printf '%s\n' '{"id":"quickadd"}' > "$work/.obsidian/plugins/quickadd/manifest.json"
printf '%s\n' '{"daily-notes":true}' > "$work/.obsidian/core-plugins.json"
printf '%s\n' '{"choices":[{"id":"custom","name":"用户入口"},{"id":"sunday-note-create-diary","name":"创建今日日记"}]}' > "$work/.obsidian/plugins/quickadd/data.json"
bash "$ROOT/install/install.sh" --vault-root "$work" --mode work --with-paper-summarizer >/dev/null
for layer in 工作资料 工作记录/每日 工作记录/每周 工作记录/每月 工作项目; do
  test -d "$work/$layer" || fail "work directory missing: $layer"
done
for forbidden in 个人模板 个人上下文.md 个人写作 assets/个人 .agents/skills/sunday-note-context; do
  test ! -e "$work/$forbidden" || fail "work mode created personal content: $forbidden"
done
test ! -d "$work/个人记录" || fail "work mode created personal records"
test -d "$work/知识库" || fail "work wiki missing"
for name in 每日记录 每周记录 每月记录; do
  assert_same_file "$ROOT/templates/work/$name.md" "$work/工作模板/$name.md"
done
assert_source_tree_exported "$ROOT/skills/sunday-note-ingest" "$work/.agents/skills/sunday-note-ingest"
assert_source_tree_exported "$ROOT/skills/sunday-note-query" "$work/.agents/skills/sunday-note-query"
assert_source_tree_exported "$ROOT/skills/paper-summarizer" "$work/.agents/skills/paper-summarizer"
assert_file_contains "$work/AGENTS.md" '## 工作模式'
assert_file_contains "$work/.sunday-note-agent/install-mode" 'work'
assert_file_contains "$work/.obsidian/daily-notes.json" '工作记录/每日'
assert_file_contains "$work/.obsidian/plugins/calendar/data.json" '工作模板/每周记录.md'
assert_file_contains "$work/首页.md" "[[工作记录/每周]]"
assert_file_contains "$work/首页.md" "[[工作项目]]"
assert_file_contains "$work/首页.md" "[[知识库]]"
python - "$work" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
choices = json.loads((root / '.obsidian/plugins/quickadd/data.json').read_text())['choices']
assert {c['id'] for c in choices} == {'custom', 'sunday-note-create-daily', 'sunday-note-create-weekly', 'sunday-note-create-monthly'}
daily = next(c for c in choices if c['id'] == 'sunday-note-create-daily')
assert daily['macro']['commands'][0]['settings'] == {'mode': 'work'}
assert '个人' not in (root / '首页.md').read_text()
PY
cp "$work/AGENTS.md" "$TMP_ROOT/work-agents-before"
cp "$work/.obsidian/plugins/quickadd/data.json" "$TMP_ROOT/work-quickadd-before"
bash "$ROOT/install/install.sh" --vault-root "$work" >/dev/null
assert_same_file "$TMP_ROOT/work-agents-before" "$work/AGENTS.md"
assert_same_file "$TMP_ROOT/work-quickadd-before" "$work/.obsidian/plugins/quickadd/data.json"
test ! -e "$work/个人记录/个人上下文.md" || fail "update forgot work mode"

work_preserved="$TMP_ROOT/work-preserved"
mkdir -p "$work_preserved/SundayNoteAgent"
bash "$ROOT/install/install.sh" --vault-root "$work_preserved" --mode work --routine-templates preserve >/dev/null
test ! -e "$work_preserved/工作模板" || fail "preserve created work templates"
test ! -e "$work_preserved/个人模板" || fail "preserve created personal templates"
if bash "$ROOT/install/install.sh" --vault-root "$work" --mode invalid >/dev/null 2>&1; then
  fail "invalid mode accepted"
fi
assert_same_file "$TMP_ROOT/work-agents-before" "$work/AGENTS.md"

printf '%s\n' 'invalid' > "$work/.sunday-note-agent/install-mode"
if bash "$ROOT/install/install.sh" --vault-root "$work" >/dev/null 2>&1; then
  fail "corrupt saved mode silently fell back to personal"
fi
assert_same_file "$TMP_ROOT/work-agents-before" "$work/AGENTS.md"
printf '%s\n' 'work' > "$work/.sunday-note-agent/install-mode"

cp "$vault/AGENTS.md" "$TMP_ROOT/personal-agents-before-work"
if bash "$ROOT/install/install.sh" --vault-root "$vault" --mode work >/dev/null 2>&1; then
  fail "work mode accepted personal response instructions"
fi
assert_same_file "$TMP_ROOT/personal-agents-before-work" "$vault/AGENTS.md"
assert_file_contains "$vault/.sunday-note-agent/install-mode" 'personal'

sync_vault="$TMP_ROOT/sync-vault"
mkdir -p "$sync_vault/SundayNoteAgent"
printf '%s\n' '!/个人资料/**' '#include user.stignore' '/custom-local' > "$sync_vault/.stignore"
cp "$sync_vault/.stignore" "$TMP_ROOT/user-stignore"
bash "$ROOT/install/install.sh" --vault-root "$sync_vault" --mode work >/dev/null
python - "$sync_vault/.stignore" "$TMP_ROOT/user-stignore" <<'PY'
from pathlib import Path
import sys
text = Path(sys.argv[1]).read_text()
assert text.endswith(Path(sys.argv[2]).read_text())
assert '!/工作项目' not in text
for path in ('.import_files', '.logs'):
    assert f'\n{path}\n' in text
assert text.index('\n*\n') < text.index('!/个人资料/**')
PY
cp "$sync_vault/.stignore" "$TMP_ROOT/work-stignore"
bash "$ROOT/install/install.sh" --vault-root "$sync_vault" >/dev/null
assert_same_file "$TMP_ROOT/work-stignore" "$sync_vault/.stignore"
bash "$ROOT/install/install.sh" --vault-root "$sync_vault" --mode personal >/dev/null
python - "$sync_vault/.stignore" "$TMP_ROOT/user-stignore" <<'PY'
from pathlib import Path
import sys
text = Path(sys.argv[1]).read_text()
assert text.endswith(Path(sys.argv[2]).read_text())
managed = text.split('// END SundayNoteAgent managed ignores')[0]
assert '\n.import_files\n' in managed
assert '/个人' not in managed and '/个人写作' not in managed
PY

# Cleanup must reject abnormal targets before any managed content is changed.
for kind in directory file-link scripts-link skill-link; do
  guarded="$TMP_ROOT/query-cleanup-$kind"
  query_dir="$guarded/.agents/skills/sunday-note-query"
  mkdir -p "$guarded/SundayNoteAgent" "$query_dir/scripts"
  printf '%s\n' sentinel > "$guarded/AGENTS.md"
  outside="$TMP_ROOT/query-outside-$kind"
  mkdir -p "$outside/scripts"
  printf '%s\n' untouched > "$outside/update_query_header.py"
  case "$kind" in
    directory) mkdir "$query_dir/scripts/update_query_header.py" ;;
    file-link) ln -s "$outside/update_query_header.py" "$query_dir/scripts/update_query_header.py" ;;
    scripts-link) rmdir "$query_dir/scripts"; ln -s "$outside" "$query_dir/scripts" ;;
    skill-link) rmdir "$query_dir/scripts" "$query_dir"; ln -s "$outside" "$query_dir" ;;
  esac
  if bash "$ROOT/install/install.sh" --vault-root "$guarded" >"$TMP_ROOT/cleanup-$kind.out" 2>&1; then
    fail "abnormal query cleanup target accepted: $kind"
  fi
  assert_file_contains "$guarded/AGENTS.md" sentinel
  assert_file_contains "$outside/update_query_header.py" untouched
done

echo "install fixture passed"
