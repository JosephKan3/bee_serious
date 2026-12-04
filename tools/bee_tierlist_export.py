"""bee_tierlist_export.py: docs/bee_tierlist.md -> docs/bee_tierlist.xlsx + .csv for crowdsourcing.

  python -I tools/bee_tierlist_export.py

One row per bee, in tier-list order, with its yields joined from docs/bee_yields.md, then empty
columns for a reviewer's own grades and comments (dropdowns S-F in the xlsx).
"""
import csv
import os
import re

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.worksheet.datavalidation import DataValidation

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCS = os.path.join(REPO, "docs")


def cells(line):
    return [x.strip() for x in line.strip().strip("|").split("|")]


yields = {}
for line in open(os.path.join(DOCS, "bee_yields.md"), encoding="utf-8"):
    c = cells(line)
    if line.startswith("|") and len(c) >= 5 and c[0] not in ("Bee", "Comb") and not c[0].startswith("-"):
        yields.setdefault((c[0], c[1]), (c[2], c[3]))

rows, tier = [], None
for line in open(os.path.join(DOCS, "bee_tierlist.md"), encoding="utf-8"):
    m = re.match(r"## (\w) tier", line)
    if m:
        tier = m.group(1)
        continue
    c = cells(line)
    if tier and line.startswith("|") and len(c) == 7 and c[0] != "Bee" and not c[0].startswith("-"):
        name, quest = c[0].replace(" 📜", ""), "📜" in c[0]
        y, o = yields.get((name, c[1]), ("", ""))
        rows.append([len(rows) + 1, tier, name, c[1], "yes" if quest else "", c[2], c[3], c[4], c[5], c[6], y, o])

HEAD = ["Rank", "Tier", "Bee", "Mod", "Quest", "Product", "Parent", "Why", "Works in (alveary)",
        "Breed (cheapest recipe, alveary)", "Centrifuge yields",
        "Other machines", "Your tier", "Your product", "Your parent", "Comment"]
VOTE = HEAD.index("Your tier")

with open(os.path.join(DOCS, "bee_tierlist.csv"), "w", newline="", encoding="utf-8-sig") as f:
    w = csv.writer(f)
    w.writerow(HEAD)
    for r in rows:
        w.writerow(r + [""] * (len(HEAD) - len(r)))

wb = Workbook()
ws = wb.active
ws.title = "Tier list"
ws.append(HEAD)
for r in rows:
    ws.append(r + [""] * (len(HEAD) - len(r)))

COLOR = {"S": "FF7F7F", "A": "FFBF7F", "B": "FFDF7F", "C": "FFFF7F", "D": "BFFF7F", "F": "7FBFFF"}
WIDTH = [6, 5, 20, 12, 7, 8, 7, 60, 34, 70, 50, 40, 9, 11, 10, 40]
bold = Font(bold=True)
for i, wd in enumerate(WIDTH, 1):
    ws.column_dimensions[ws.cell(1, i).column_letter].width = wd
    ws.cell(1, i).font = bold
    if i > VOTE:
        ws.cell(1, i).fill = PatternFill("solid", fgColor="D9E1F2")
for row in ws.iter_rows(min_row=2):
    for col in (1, 5, 6):  # Tier, Product, Parent
        g = row[col].value
        if g in COLOR:
            row[col].fill = PatternFill("solid", fgColor=COLOR[g])
            row[col].alignment = Alignment(horizontal="center")
    for col in (7, 8, 9, 10, 11):
        row[col].alignment = Alignment(wrap_text=True, vertical="top")
ws.freeze_panes = "D2"
ws.auto_filter.ref = ws.dimensions
dv = DataValidation(type="list", formula1='"S,A,B,C,D,F"', allow_blank=True)
ws.add_data_validation(dv)
last = ws.max_row
for col in range(VOTE + 1, VOTE + 4):
    letter = ws.cell(1, col).column_letter
    dv.add("{0}2:{0}{1}".format(letter, last))

notes = wb.create_sheet("How to read")
for line in [
    "GTNH bee tier list: one row per bee species (" + str(len(rows)) + ").",
    "",
    "Product = how valuable the bee's own output is in GTNH (hand-graded).",
    "Parent = how much it matters for breeding other valuable bees (computed from the cheapest breeding",
    "  trees to every B-or-better product bee; base hive bees capped at C).",
    "Tier = Product, or Parent one tier lower if that is higher; one up when both are A or better.",
    "Quest = has a quest in the GTNH Bee Breeding questline.",
    "Works in (alveary): the bee's own climate and the cheapest alveary build for it in a Plains pen.",
    "Breed: cheapest recipe (♀ = princess), the climate its mutation runs in + build, other conditions.",
    "Centrifuge yields / Other machines: what the bee's combs turn into (combs already translated).",
    "",
    "Please fill the blue columns: Your tier / Your product / Your parent (S-F dropdowns) and a Comment.",
    "Leave a cell blank if you agree.",
]:
    notes.append([line])
notes.column_dimensions["A"].width = 110
wb.save(os.path.join(DOCS, "bee_tierlist.xlsx"))
print("rows", len(rows))
