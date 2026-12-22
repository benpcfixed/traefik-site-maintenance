"""Line coverage of the bash scripts, from an xtrace log (see run.sh)."""

import pathlib
import re
import sys

SCRIPTS = ("maintenance.sh", "install.sh", "uninstall.sh", "lib/common.sh")
# Lines that bash never reports: structure, continuations, function headers.
SILENT = re.compile(
    r"""^\s*(\#.*|\}.*|\)|fi|done(\s.*)?|else|then|do|esac|\{|;;|'.*|[\w|*"'-]+\)(\s*;;)?|"?\s*\|\|.*|&&.*|\|.*|>.*|(\w+)\(\)\s*(\{|\().*)?$"""
)


def executable(text):
    """{line: lines of the same statement}."""
    result, first, heredoc, quoted, continued = {}, 0, None, False, False
    for number, line in enumerate(text.splitlines(), 1):
        if heredoc:
            heredoc = None if line.strip() == heredoc else heredoc
            continue
        inside = quoted
        # Texts and arrays spread over several lines count as their first line.
        if re.search(r"(=\(|=')\s*$", line) or re.search(r"""^[^']*='[^']*$""", line):
            quoted = True
        elif quoted and re.search(r"""(^\s*\)$|'$|';?$)""", line):
            quoted = False
        if not inside and not continued and not SILENT.match(line):
            first = number
            result[first] = {number}
        elif (inside or continued) and first in result:
            result[first].add(number)
        continued = line.endswith("\\")
        found = re.search(r"<<-?\s*'?(\w+)'?", line)
        if found and "<<<" not in line:
            heredoc = found.group(1)
    return result


def main(log, root):
    hit = {}
    for match in re.finditer(r"\+@(\S+?):(\d+)@", pathlib.Path(log).read_text(errors="replace")):
        path = match.group(1)
        for script in SCRIPTS:
            if path.endswith("/" + script):
                hit.setdefault(script, set()).add(int(match.group(2)))
    total = missed = 0
    for script in SCRIPTS:
        lines = executable((pathlib.Path(root) / script).read_text())
        lost = [n for n, statement in lines.items() if not statement & hit.get(script, set())]
        total, missed = total + len(lines), missed + len(lost)
        print(f"{script}: {len(lines) - len(lost)}/{len(lines)}", f"not run: {lost}" if lost else "")
    rate = 100 * (total - missed) / total
    print(f"bash lines: {rate:.1f} %")
    return 0 if rate >= MINIMUM else 1


MINIMUM = 100
if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
