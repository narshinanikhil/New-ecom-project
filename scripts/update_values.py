import pathlib,sys,re
path=pathlib.Path(sys.argv[1]); repo=sys.argv[2]; tag=sys.argv[3]
s=path.read_text()
s=re.sub(r'(?m)^(  repository: ).*$',lambda m:m.group(1)+repo,s)
s=re.sub(r'(?m)^(  tag: ).*$',lambda m:m.group(1)+tag,s)
path.write_text(s)
