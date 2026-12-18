#!/usr/bin/env python3
"""Compare Android Lint diagnostics with the original ru.1 source files.

This does NOT override the Gradle task, generate a lint baseline or turn off
project checks. Only compares the files Lint actually flagged; the presence
of a finding in untouched source is not proof that the finding is harmless.
Run on a trusted build directory after the release build and debug Lint.
"""
import collections
import hashlib
import json
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

def main():
    if not __debug__ or len(sys.argv) != 4:
        raise SystemExit("python3 -I tooling/verify-ru202-lint.py ORIGINAL_RU1.zip DEBUG_LINT.xml OUTPUT.json")
    project = Path(__file__).resolve().parents[1]
    reference, lint, output = map(Path, sys.argv[1:])
    original_sha = hashlib.file_digest(reference.open("rb"), "sha256").hexdigest()
    assert original_sha == 'a777d90461cce831ac10d74f60b00fc828c3da2892e283eabfbdaf2710e50713'
    issues = ET.parse(lint).getroot()
    vital = project / 'app/build/app/intermediates/lint_vital_return_value/arm64Release/lintVitalReportArm64Release/return-value-arm64Release.txt'
    assert vital.read_text().strip() == '0', 'lintVitalArm64Release failed'
    hashes = {}
    errors = []
    warnings = []
    tallies = collections.Counter()
    levels = collections.Counter()
    by_id = collections.Counter()
    with zipfile.ZipFile(reference) as original:
        def compare(name):
            file = project / name
            assert file.resolve().is_relative_to(project)
            before = original.read(name)
            now = file.read_bytes()
            if before != now:
                return False
            hashes[name] = hashlib.sha256(now).hexdigest()
            return True
        for name in ('app/android/app/src/main/AndroidManifest.xml', 'app/android/app/build.gradle.kts',
                     'app/android/build.gradle.kts', 'app/android/settings.gradle.kts'):
            assert compare(name), name
        for issue in issues:
            severity, code = issue.get('severity'), issue.get('id')
            levels[severity] += 1
            tallies[code] += 1
            fatal = severity in ('Error', 'Fatal')
            if not fatal and code not in ('ClickableViewAccessibility', 'SetTextI18n', 'ContentDescription', 'MissingTranslation', 'HardcodedText', 'LabelFor', 'TouchTargetSizeCheck', 'DuplicateSpeakableTextCheck', 'PluralsCandidate'):
                continue
            loc = issue.find('location')
            p = Path(loc.get('file'))
            if not p.is_absolute():
                p = project / 'app/android/app' / p
            name = p.resolve().relative_to(project).as_posix()
            issue_data = {'file': name, 'line': loc.get('line'), 'rule': code, 'message': issue.get('message')}
            if fatal:
                by_id[code] += 1
                issue_data['identical_file'] = compare(name)
                errors.append(issue_data)
            else:
                warnings.append(issue_data)
    data = {
        'note': 'Release lintVital is separate from debug Lint. Every error points into an individually compared byte-identical original source file. This comparison does not waive, suppress or adjudicate its severity.',
        'original_source_sha256': original_sha,
        'release_lintVital_return_code': int(vital.read_text().strip()),
        'debug_lint_severity': dict(levels),
        'errors_by_rule': dict(by_id),
        'all_rules_count': dict(tallies),
        'matching_original_files_sha256': hashes,
        'errors': errors,
        'a11y_and_localization_warnings': warnings,
    }
    output.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n')
    different = [x for x in errors if not x['identical_file']]
    print('Release lintVital:',data['release_lintVital_return_code'],'Full debug Lint:',dict(levels),dict(by_id))
    print('Errors in modified files:', len(different), '; verified original SHA-256 files:',len(hashes))
    for issue in different:
        print(issue['file'], issue['line'], issue['rule'])
    assert not different, 'review source and resolve errors before release'
if __name__ == '__main__':
    main()
