"""Replace only the source globe's embedded medallion and validate every geometry buffer."""
import hashlib
import json
import struct
from pathlib import Path

HERE=Path(__file__).resolve().parent
ASSETS=HERE.parent/'assets'


def read(path):
    raw=path.read_bytes()
    magic,version,size=struct.unpack_from('<4sII',raw)
    assert (magic,version,size)==(b'glTF',2,len(raw))
    n,kind=struct.unpack_from('<I4s',raw,12);assert kind==b'JSON'
    size,kind=struct.unpack_from('<I4s',raw,20+n);assert kind==b'BIN\0'
    return json.loads(raw[20:20+n]),raw[28+n:28+n+size]


def payload(buf,view):
    at=view.get('byteOffset',0)
    return buf[at:at+view['byteLength']]


def pad(buf,value):
    return buf+value*((-len(buf))%4)


def build():
    source=ASSETS/'tac9-globe.glb'
    model,raw=read(source)
    view_id=next(i['bufferView'] for i in model['images'] if i['name']=='TaC9_Emblem')
    png=(ASSETS/'globe-suite-artwork.png').read_bytes()
    new=bytearray()
    for i,v in enumerate(model['bufferViews']):
        data=png if i==view_id else payload(raw,v)
        v['byteOffset']=len(new);v['byteLength']=len(data)
        new+=pad(data,b'\0')
    model['buffers'][0]['byteLength']=len(new)
    meta=pad(json.dumps(model,ensure_ascii=False,separators=(',',':')).encode(),b' ')
    out=ASSETS/'tac9-globe-studio.glb'
    out.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(meta)+len(new))+struct.pack('<I4s',len(meta),b'JSON')+meta+struct.pack('<I4s',len(new),b'BIN\0')+new)
    src,original=read(source);built,verified=read(out)
    assert all(src[k]==built[k] for k in src if k not in ('buffers','bufferViews'))
    for i,(a,b) in enumerate(zip(src['bufferViews'],built['bufferViews'])):
        assert payload(verified,b)==(png if view_id==i else payload(original,a))
    proof=HERE.parent/'verification'/'wordmark-comparison'/'original-geometry.json'
    report={'modelSha256':hashlib.sha256(out.read_bytes()).hexdigest(),'sourceSha256':hashlib.sha256(source.read_bytes()).hexdigest(),'originalBufferViews':len(src['bufferViews']),'allExceptCapImageByteIdentical':True,'meshes':len(model['meshes']),'originalNodes':len(model['nodes']),'sourceAnimationPreserved':True,'sourceShellImagePreserved':True}
    proof.write_text(json.dumps(report,indent=2))
    print(json.dumps(report))


if __name__=='__main__':build()

