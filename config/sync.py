from __future__ import annotations

import re
import json
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

try:
    from openpyxl import load_workbook
    from openpyxl.utils import get_column_letter
except ModuleNotFoundError as exc:
    print("[Error] Missing Python package: openpyxl")
    print("Install it with: python -m pip install openpyxl")
    raise SystemExit(2) from exc


CONFIG_DIR = Path(__file__).resolve().parent
ENUMS_PATH = CONFIG_DIR / "luban" / "__enums__.xlsx"
TABLES_DIR = CONFIG_DIR / "tables"
DROPDOWN_SHEET_NAME = "_dropdown"
DROPDOWN_END_ROW = 1000
DROPDOWN_END_COL = 22  # B:V is the styled/editable range in our current templates.
ENUM_PATTERN = re.compile(r"(?:^|\s)enum\s*=\s*([A-Za-z_][A-Za-z0-9_.]*)\b")


@dataclass(frozen=True)
class EnumMarker:
    sheet_name: str
    row: int
    col: int
    enum_name: str
    data_start_row: int


def _is_blank(value: object) -> bool:
    return value is None or str(value).strip() == ""


def _sanitize_defined_name(enum_name: str) -> str:
    name = re.sub(r"[^A-Za-z0-9_]", "_", enum_name)
    if not name or not re.match(r"[A-Za-z_]", name[0]):
        name = f"Enum_{name}"
    else:
        name = f"Enum_{name}"
    return name


def _enum_lookup_keys(enum_name: str) -> list[str]:
    keys = [enum_name]
    if "." in enum_name:
        keys.append(enum_name.rsplit(".", 1)[-1])
    return keys


def load_enums(path: Path) -> dict[str, list[str]]:
    wb = load_workbook(path, data_only=True, read_only=True)
    ws = wb.active
    enums_by_full_name: dict[str, list[str]] = {}
    current_enum: str | None = None

    for row in range(4, ws.max_row + 1):
        enum_cell = ws.cell(row, 2).value
        item_cell = ws.cell(row, 8).value

        if not _is_blank(enum_cell):
            current_enum = str(enum_cell).strip()
            enums_by_full_name.setdefault(current_enum, [])

        if current_enum and not _is_blank(item_cell):
            enums_by_full_name[current_enum].append(str(item_cell).strip())

    result: dict[str, list[str]] = {}
    for full_name, items in enums_by_full_name.items():
        result[full_name] = items
        short_name = full_name.rsplit(".", 1)[-1]
        result.setdefault(short_name, items)
    return result


def find_data_start_row(ws) -> int:
    # Luban header blocks may contain blank separator rows, so the last ## row defines their boundary.
    max_row = ws.max_row or 0
    last_header_row = 0
    for row in range(1, max_row + 1):
        row_tag = ws.cell(row, 1).value
        if isinstance(row_tag, str) and row_tag.strip().startswith("##"):
            last_header_row = row

    if last_header_row > 0:
        return last_header_row + 1
    return max_row + 1


def find_enum_markers(wb) -> list[EnumMarker]:
    markers: list[EnumMarker] = []
    for ws in wb.worksheets:
        if ws.title == DROPDOWN_SHEET_NAME:
            continue

        data_start_row = find_data_start_row(ws)
        # Only scan header rows before the data start row.
        for row in range(1, data_start_row):
            row_tag = ws.cell(row, 1).value
            if not (isinstance(row_tag, str) and row_tag.strip().startswith("##")):
                continue
            # Scheme 1: put "enum=CondType" in a legal ## comment row cell.
            max_column = ws.max_column or 1
            for col in range(2, max_column + 1):
                value = ws.cell(row, col).value
                if not isinstance(value, str):
                    continue
                match = ENUM_PATTERN.search(value)
                if match:
                    markers.append(
                        EnumMarker(
                            sheet_name=ws.title,
                            row=row,
                            col=col,
                            enum_name=match.group(1),
                            data_start_row=data_start_row,
                        )
                    )
    return markers


def build_workbook_plan(path: Path, enums: dict[str, list[str]]) -> dict | None:
    # read_only keeps this usable while WPS has the workbook open. The user still
    # needs to save header edits before syncing so the file on disk contains them.
    wb = load_workbook(path, data_only=True, read_only=True)
    markers = find_enum_markers(wb)
    if not markers:
        return None

    enum_names = sorted({marker.enum_name for marker in markers})
    enum_payloads = []
    defined_names: dict[str, str] = {}

    for enum_name in enum_names:
        items = None
        for key in _enum_lookup_keys(enum_name):
            if key in enums:
                items = enums[key]
                break
        if items is None:
            raise ValueError(f"Enum not found in __enums__.xlsx: {enum_name}")
        if not items:
            raise ValueError(f"Enum has no items in __enums__.xlsx: {enum_name}")

        defined_name = _sanitize_defined_name(enum_name)
        defined_names[enum_name] = defined_name
        enum_payloads.append(
            {
                "enum_name": enum_name,
                "defined_name": defined_name,
                "items": items,
            }
        )

    marker_payloads = []
    for marker in markers:
        col_letter = get_column_letter(marker.col)
        marker_payloads.append(
            {
                "sheet_name": marker.sheet_name,
                "col_letter": col_letter,
                "data_start_row": marker.data_start_row,
                "data_end_row": DROPDOWN_END_ROW,
                "enum_name": marker.enum_name,
                "defined_name": defined_names[marker.enum_name],
            }
        )

    return {
        "path": str(path),
        "enums": enum_payloads,
        "markers": marker_payloads,
    }


def apply_plan_with_wps(plan: dict) -> None:
    with tempfile.TemporaryDirectory(prefix="worldtree_sync_") as temp_dir:
        temp_path = Path(temp_dir)
        plan_path = temp_path / "dropdown_plan.json"
        script_path = temp_path / "apply_dropdowns.ps1"
        plan_path.write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")
        script_path.write_text(WPS_APPLY_SCRIPT, encoding="utf-8-sig")

        completed = subprocess.run(
            [
                "powershell",
                "-NoProfile",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                str(script_path),
                "-PlanPath",
                str(plan_path),
            ],
            cwd=CONFIG_DIR,
            text=True,
            capture_output=True,
        )
        stdout_lines = [
            line
            for line in completed.stdout.splitlines()
            if line.strip() and line.strip() not in {"True", "False"}
        ]
        if stdout_lines:
            print("\n".join(stdout_lines))
        if completed.returncode != 0:
            if completed.stderr.strip():
                print(completed.stderr.strip())
            raise RuntimeError(f"WPS COM sync failed with code {completed.returncode}")

    for workbook_plan in plan["workbooks"]:
        verify_workbook_plan(workbook_plan)


def verify_workbook_plan(workbook_plan: dict) -> None:
    """Verify that WPS persisted the dropdown sheet and every planned validation."""
    path = Path(workbook_plan["path"])
    wb = load_workbook(path, data_only=False, read_only=False)
    try:
        if DROPDOWN_SHEET_NAME not in wb.sheetnames:
            raise RuntimeError(f"{path.name}: missing hidden {DROPDOWN_SHEET_NAME} sheet")
        drop = wb[DROPDOWN_SHEET_NAME]
        if drop.sheet_state != "hidden":
            raise RuntimeError(f"{path.name}: {DROPDOWN_SHEET_NAME} sheet is not hidden")

        for enum in workbook_plan["enums"]:
            defined_name = wb.defined_names.get(enum["defined_name"])
            if defined_name is None:
                raise RuntimeError(f"{path.name}: missing defined name {enum['defined_name']}")

        for marker in workbook_plan["markers"]:
            ws = wb[marker["sheet_name"]]
            expected_range = (
                f"{marker['col_letter']}{marker['data_start_row']}"
                f":{marker['col_letter']}{marker['data_end_row']}"
            )
            expected_formula = marker["defined_name"]
            found = any(
                str(validation.sqref) == expected_range
                and str(validation.formula1).lstrip("=") == expected_formula
                for validation in ws.data_validations.dataValidation
            )
            if not found:
                raise RuntimeError(f"{path.name}: missing validation {expected_range}")
    finally:
        wb.close()


WPS_APPLY_SCRIPT = r'''
param([Parameter(Mandatory=$true)][string]$PlanPath)

function Get-OrCreate-WpsApp {
  try {
    return [Runtime.InteropServices.Marshal]::GetActiveObject("ket.Application")
  } catch {
    try {
      $app = New-Object -ComObject ket.Application
      $app.Visible = $false
      return $app
    } catch {
      $app = New-Object -ComObject Excel.Application
      $app.Visible = $false
      return $app
    }
  }
}

function Get-ColumnLetter([int]$ColumnNumber) {
  $result = ""
  while ($ColumnNumber -gt 0) {
    $mod = ($ColumnNumber - 1) % 26
    $result = [char](65 + $mod) + $result
    $ColumnNumber = [math]::Floor(($ColumnNumber - $mod) / 26)
  }
  return $result
}

function Get-Workbook($app, [string]$Path) {
  foreach ($wb in @($app.Workbooks)) {
    try {
      if ([string]::Equals($wb.FullName, $Path, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $wb
      }
    } catch {}
  }
  return $app.Workbooks.Open($Path)
}

function Get-OrCreate-Sheet($wb, [string]$Name) {
  foreach ($ws in @($wb.Worksheets)) {
    if ($ws.Name -eq $Name) {
      return $ws
    }
  }
  $sheet = $wb.Worksheets.Add($null, $wb.Worksheets.Item($wb.Worksheets.Count))
  $sheet.Name = $Name
  return $sheet
}

$plan = Get-Content -Path $PlanPath -Raw -Encoding UTF8 | ConvertFrom-Json
$app = Get-OrCreate-WpsApp
$app.DisplayAlerts = $false

foreach ($workbookPlan in @($plan.workbooks)) {
  $wb = Get-Workbook $app $workbookPlan.path
  $drop = Get-OrCreate-Sheet $wb "_dropdown"
  $drop.Cells.Clear()

  for ($i = $wb.Names.Count; $i -ge 1; $i--) {
    try {
      $name = $wb.Names.Item($i)
      if ($name.Name -like "Enum_*") {
        $name.Delete()
      }
    } catch {}
  }

  $enumCol = 1
  foreach ($enum in @($workbookPlan.enums)) {
    $drop.Cells.Item(1, $enumCol).Value2 = $enum.enum_name
    $row = 2
    foreach ($item in @($enum.items)) {
      $drop.Cells.Item($row, $enumCol).Value2 = $item
      $row += 1
    }

    $colLetter = Get-ColumnLetter $enumCol
    $lastRow = [Math]::Max(2, $row - 1)
    $ref = "='_dropdown'!`$$colLetter`$2:`$$colLetter`$$lastRow"
    $null = $wb.Names.Add($enum.defined_name, $ref)
    $enumCol += 1
  }

  foreach ($marker in @($workbookPlan.markers)) {
    $ws = $wb.Worksheets.Item($marker.sheet_name)
    $address = "$($marker.col_letter)$($marker.data_start_row):$($marker.col_letter)$($marker.data_end_row)"
    $range = $ws.Range($address)
    try { $range.Validation.Delete() } catch {}
    # xlValidateList=3, xlValidAlertStop=1, xlBetween=1
    $null = $range.Validation.Add(3, 1, 1, "=$($marker.defined_name)")
    [void]($range.Validation.IgnoreBlank = $true)
    [void]($range.Validation.InCellDropdown = $true)
    [void]($range.Validation.ErrorTitle = "Invalid enum value")
    [void]($range.Validation.ErrorMessage = "Select a value from enum $($marker.enum_name).")
  }

  try { [void]($drop.Visible = 0) } catch {}
  [void]$wb.Save()
  Write-Output "[WPS] Synced $($workbookPlan.path)"
}
'''


def main() -> int:
    if not ENUMS_PATH.exists():
        print(f"[Error] Missing enum workbook: {ENUMS_PATH}")
        return 1
    if not TABLES_DIR.exists():
        print(f"[Error] Missing tables directory: {TABLES_DIR}")
        return 1

    enums = load_enums(ENUMS_PATH)
    table_paths = sorted(path for path in TABLES_DIR.rglob("*.xlsx") if not path.name.startswith("~$"))
    print(f"[Scan] Table workbooks: {len(table_paths)}")

    workbook_plans = []
    total_markers = 0
    for path in table_paths:
        try:
            workbook_plan = build_workbook_plan(path, enums)
        except Exception as exc:
            print(f"[Error] Failed to read sync markers from {path}: {exc}")
            return 1

        if workbook_plan:
            workbook_plans.append(workbook_plan)
            markers = workbook_plan["markers"]
            print(f"[Sync] {path.name}")
            for marker in markers:
                print(
                    f"  - {marker['sheet_name']}!{marker['col_letter']}{marker['data_start_row']}:"
                    f"{marker['col_letter']}{DROPDOWN_END_ROW} <- {marker['enum_name']}"
                )
            total_markers += len(markers)
        else:
            print(f"[Scan] {path.relative_to(TABLES_DIR)}: no enum markers")

    if total_markers == 0:
        print("[Sync] No enum= markers found.")
    else:
        try:
            apply_plan_with_wps({"workbooks": workbook_plans})
        except Exception as exc:
            print(f"[Error] Failed to apply dropdowns through WPS: {exc}")
            return 1
        print(f"[Sync] Done. Workbooks scanned: {len(table_paths)}; dropdown columns: {total_markers}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
