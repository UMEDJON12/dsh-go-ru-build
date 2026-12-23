"""Generate side-by-side comparisons only in an isolated CI checkout."""
import hashlib, io, json, subprocess
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw

out = Path('/tmp/screen-review')
out.mkdir(exist_ok=True)
rows = {}
for name in subprocess.check_output(['git','diff','--relative','--name-only','--','test']).decode().splitlines():
    if '/goldens/' not in name or not name.endswith('.png'):
        continue
    actual = Path(name).read_bytes()
    original = subprocess.check_output(['git','show','HEAD:app/'+name])
    old, new = [Image.open(io.BytesIO(data)).convert('RGBA') for data in (original, actual)]
    if old.size != new.size:
        print(name, old.size, new.size)
        diff = ImageChops.difference(old.resize(new.size),new).convert('RGB')
    else:
        diff = ImageChops.difference(old,new).convert('RGB')
    if not diff.getbbox() and old.getchannel('A').tobytes() == new.getchannel('A').tobytes():
        continue
    key = hashlib.sha256(actual).hexdigest()
    rows[name] = key
    result = Image.new('RGB',(720,490),'#222222')
    for i,pic in enumerate((old,new,diff)):
        pic.thumbnail((238,458))
        result.paste(pic,(i*240,25))
    ImageDraw.Draw(result).text((4,3),name,fill='white')
    result.save(out/(key+'.jpg'), quality=82)
(out/'data.json').write_text(json.dumps(rows, indent=1))
print(len(rows), 'changed screens')
