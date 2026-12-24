"""Dump the UI cue sheet (shot, frame, screen, t, action) for ui_render.js"""
import sys,os,json; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from shots import *
o=[]
for k,fn in SHOTS.items():
    reset(); d=fn()
    if d["ui"]: o+=[[f"{k}_{f:04d}",*d["ui"](f)] for f in range(d["n"])]
json.dump(o,open(sys.argv[1],"w"))
