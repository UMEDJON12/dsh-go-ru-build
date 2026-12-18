#!/usr/bin/env python3
"""Read-only review inventory of authored Flutter UI and error handlers.

Run: python3 app/tool/audit_ru_ui.py --json /private/ui-inventory.json --candidates /private/ui-candidates.tsv
Signals are syntactic review candidates. It is not an Android semantics dump or completeness claim.
"""
import argparse
from collections import Counter
import importlib.util
import json
import re
from pathlib import Path

root=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('l10n_scan',root/'tool/l10n_scan.py')
literal_scanner=importlib.util.module_from_spec(spec);spec.loader.exec_module(literal_scanner)
ru=json.loads((root/'lib/l10n/app_ru.arb').read_text())
en=json.loads((root/'lib/l10n/app_en.arb').read_text())
zh=json.loads((root/'lib/l10n/app_zh.arb').read_text())
assert set(x for x in en if not x.startswith('@'))==set(x for x in ru if not x.startswith('@'))==set(x for x in zh if not x.startswith('@'))
actor=re.compile(r'\b(?P<kind>[A-Z][\w]*(?:Button|Tile|Switch|Checkbox|Chip|Field|MenuItem|Popover|Tap|Link)|InkWell|InkResponse|GestureDetector|Semantics|ExcludeSemantics|FocusTraversalGroup|DropdownMenuItem)\s*(?:<[^\r\n>]{1,64}>)?\s*\(')
props=re.compile(r'\b(?:label|tooltip|hintText|labelText|helperText|semanticLabel|semanticsLabel|title|subtitle|errorText|message|barrierLabel)\s*:\s*$')
render=re.compile(r'\b(?:Text|SelectableText|Tooltip|SnackBar|AlertDialog|Banner|InputDecoration|announce)\s*\(\s*$')
error=re.compile(r'\b(?:FormatException|StateError|ArgumentError|TimeoutException|PlatformException|DshError|[A-Z]\w+Exception)\s*\(\s*$')
lref=re.compile(r'\b(?:l10n|appL10n)\.([a-z][A-Za-z0-9_]*)\b')
lang=re.compile(r'\b(?:AppLocale\.isEnglish|AppLocale\.isChinese|AppLocale\.inline|languageCode\s*(?:==|!=)\s*[\'\"](?:zh|en)[\'\"])')
han=re.compile(r'[\u3400-\u9fff\uf900-\ufaff]')
phrase=re.compile(r"[A-Za-z][A-Za-z’'’-]{1,}[ .?!,:]+[A-Za-z][A-Za-z’'’-]{1,}")
prefix=re.compile(r'^\s*(?:https?://|file://|\.\.?/|/(?:[^\s/]+/)|[\w-]+://|--\w|\$)')
ledger={}; rows=[];total=Counter()
for p in sorted((root/'lib').rglob('*.dart')):
 s=p.relative_to(root).as_posix()
 if s.startswith('lib/l10n/gen/') or p.name.endswith('.g.dart'):continue
 source=p.read_text(); raw=source.splitlines(); lines=[line if not line.strip().startswith(("//","*")) else '' for line in raw]
 lines_to_check=set();intents={};handlers={};references={}
 def register(reg,n,text,allowed):
    m=reg.search(text)
    if m:
      allowed[n]=m.group().strip()
      return True
    return False
 for n,line in enumerate(lines,1):
    if not line:continue
    if any(key in line for key in ('catch (','onError:','onException:','errorText:','errorBuilder:','throw ','failure:','SnackBar(','ErrorView(','showErrorToast(')):
      handlers[n]=line.strip()[:150]
    a=[m['kind'] for m in actor.finditer(line)]
    if a:intents[n]=a
    keys=lref.findall(line)
    if keys:references[n]=keys
    if lang.search(line):lines_to_check.add(n)
 for n,v in literal_scanner.literals(source):
    if n<1 or n>len(lines) or not lines[n-1]:continue
    text=lines[n-1]
    if not (han.search(v) or phrase.search(v)) or prefix.search(v) or '\n' in v or len(v)>260:
      continue
    k='“'+v+'”'
    # Handle common direct call/argument sites; two-line continuations work without claiming data flow analysis.
    vraw=v.split('{}',1)[0]
    at=next((m.start() for m in re.finditer(re.escape(vraw), text) if m.start()>0),-1) if vraw else -1
    context=(lines[n-2].strip()+' ' if n>1 else '')+(text[:at-1] if at>0 else '')
    ev={}
    if register(props,n,context,ev) or register(render,n,context,ev):
      rows.append((s,n,'display-literal',v))
    elif register(error,n,context,ev):
      rows.append((s,n,'raw-error',v))
 data={'lines':len(raw),'interactive_or_semantic_sites':intents,'handlers':handlers,'l10n_refs':references,'language_variant_lines':sorted(lines_to_check)}
 ledger[s]=data
 total.update(files=1,source_lines=len(raw),interactive_or_semantic_matches=sum(map(len,intents.values())),handlers=len(handlers),language_variant_lines=len(lines_to_check),refs=sum(map(len,references.values())))
unchanged=[(k,v) for k,v in ru.items() if not k.startswith('@') and v==en.get(k) and (han.search(v) or phrase.search(v))]
report={'definitions':{'file':'each Dart source in lib except generated localization and *.g.dart','interactive_or_semantic_matches':'syntactic call-site matches including accessibility wrappers; not count of controls on devices','handlers':'distinct source lines with visible error or logging tokens, includes diagnostics not shown in UI','candidate':'direct rendered string or exception literal; not parser dataflow or external text'},'totals':dict(total),'candidate_totals':dict(Counter(x[2] for x in rows)),'equal_en_multitoken_catalog':unchanged,'files':ledger}
c=argparse.ArgumentParser();c.add_argument('--json',type=Path);c.add_argument('--candidates',type=Path);args=c.parse_args()
if args.json:args.json.write_text(json.dumps(report,ensure_ascii=False,indent=1)+'\n')
if args.candidates:args.candidates.write_text('relative_path\tline\tclass\ttext\n'+'\n'.join(f'{p}\t{n}\t{k}\t{v}' for p,n,k,v in rows)+'\n')
print(json.dumps({**dict(total),'candidate_totals':report['candidate_totals'],'coincident_with_en_for_review':len(unchanged)},ensure_ascii=False))
