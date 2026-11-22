#!/usr/bin/env python3
"""为已安装并启用的 Obsidian 插件合并项目拥有的最小配置。"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Any


def load_json(path: Path) -> Any:
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def write_json(path: Path, data: dict[str, Any]) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def plugin_is_ready(vault_root: Path, enabled: set[str], plugin_id: str) -> bool:
    plugin_dir = vault_root / ".obsidian" / "plugins" / plugin_id
    return plugin_id in enabled and (plugin_dir / "manifest.json").is_file()


def plugin_data_path(vault_root: Path, plugin_id: str) -> Path:
    vault = vault_root.resolve()
    plugin_dir = vault_root / ".obsidian" / "plugins" / plugin_id
    target = plugin_dir / "data.json"
    if plugin_dir.is_symlink() or target.is_symlink():
        raise RuntimeError(f"拒绝写入符号链接：{target}")
    if (
        not plugin_dir.resolve().is_relative_to(vault)
        or not target.resolve().is_relative_to(vault)
    ):
        raise RuntimeError(f"插件配置目标超出 vault：{target}")
    return target


def configure_calendar(vault_root: Path, config_root: Path, enabled: set[str], mode: str = "personal", preserve: bool = False) -> None:
    if not plugin_is_ready(vault_root, enabled, "calendar"):
        print("可选工作流未配置：Calendar Weekly 创建（插件未安装并启用）。")
        return
    target = plugin_data_path(vault_root, "calendar")
    current = load_json(target) if target.exists() else {}
    if not preserve:
        current.update(load_json(config_root / "calendar.json"))
        if mode == "work":
            current["weeklyNoteTemplate"] = "工作模板/每周记录.md"
    current["weeklyNoteFolder"] = "工作记录/每周" if mode == "work" else "个人记录/每周"
    write_json(target, current)
    print("已配置可选工作流：Calendar Weekly 创建。")


def configure_quickadd(vault_root: Path, config_root: Path, enabled: set[str], mode: str = "personal") -> None:
    if not plugin_is_ready(vault_root, enabled, "quickadd"):
        print("可选工作流未配置：QuickAdd Routine 自动化（插件未安装并启用）。")
        return
    target = plugin_data_path(vault_root, "quickadd")
    current = load_json(target) if target.exists() else {}
    desired_choices = load_json(config_root / "quickadd.json")["choices"]
    owned_ids = {choice["id"] for choice in desired_choices} | {"sunday-note-rollup-month-pack"}
    if mode == "work":
        desired_choices = [choice for choice in desired_choices if choice["id"] in {
            "sunday-note-create-daily", "sunday-note-create-weekly", "sunday-note-create-monthly"
        }]
        for choice in desired_choices:
            command = choice["macro"]["commands"][0]
            command["settings"] = {**command.get("settings", {}), "mode": "work"}
    kept_choices = [choice for choice in current.get("choices", []) if choice.get("id") not in owned_ids]
    kept_names = {choice.get("name") for choice in kept_choices}
    for choice in desired_choices:
        if choice["name"] in kept_names:
            print(f"QuickAdd 同名冲突：保留用户入口「{choice['name']}」，跳过托管入口。")
        else:
            kept_choices.append(choice)
    current["choices"] = kept_choices
    write_json(target, current)
    print("已配置可选工作流：QuickAdd Routine 自动化。")


def configure_daily_notes(vault_root: Path, config_root: Path, mode: str = "personal", preserve: bool = False) -> None:
    core_path = vault_root / ".obsidian" / "core-plugins.json"
    if not core_path.exists() or not load_json(core_path).get("daily-notes", False):
        return
    target = vault_root / ".obsidian" / "daily-notes.json"
    if target.is_symlink():
        raise RuntimeError(f"拒绝写入符号链接：{target}")
    current = load_json(target) if target.exists() else {}
    if not preserve:
        current.update(load_json(config_root / "daily-notes.json"))
        if mode == "work":
            current["template"] = "工作模板/每日记录.md"
    current["folder"] = "工作记录/每日" if mode == "work" else "个人记录/每日"
    write_json(target, current)
    print("已配置 Daily Notes 记录目录和模板。")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vault-root", type=Path, required=True)
    parser.add_argument("--mode", choices=("personal", "work"), default="personal")
    parser.add_argument(
        "--preserve-templates",
        action="store_true",
        help="保留 Calendar 和 Daily Notes 的模板字段",
    )
    args = parser.parse_args()

    config_root = Path(__file__).resolve().parent.parent / "config" / "obsidian"
    enabled_path = args.vault_root / ".obsidian" / "community-plugins.json"
    enabled = set(load_json(enabled_path)) if enabled_path.is_file() else set()
    configure_daily_notes(args.vault_root, config_root, args.mode, args.preserve_templates)
    configure_calendar(args.vault_root, config_root, enabled, args.mode, args.preserve_templates)
    configure_quickadd(args.vault_root, config_root, enabled, args.mode)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
