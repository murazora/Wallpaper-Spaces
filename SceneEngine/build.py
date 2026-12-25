#!/usr/bin/env python3
"""Build the renderer without SwiftPM downloads. All dependencies are in tree."""
import concurrent.futures as futures, os, sys, subprocess, shutil, platform, hashlib
from pathlib import Path
os.chdir(Path(__file__).parent)
arch = os.environ.get("WALLPAPER_ARCH", platform.machine())
minimum = os.environ.get("WALLPAPER_MIN_OS", "13.0")
if arch not in ("arm64", "x86_64") or not all(v.isdigit() for v in minimum.split(".")):
    raise SystemExit("Invalid macOS target")
build = Path(".build") / (arch + "-" + minimum)
build.mkdir(parents=True, exist_ok=True)
target = arch + "-apple-macosx" + minimum
def run(*args):
    subprocess.run(list(map(str,args)), check=True)
def needs(dest, inputs):
    return not dest.is_file() or any(p.stat().st_mtime>dest.stat().st_mtime for p in [*inputs,Path(__file__)])
def swiftmodule(module):
    inputs = sorted((Path("Sources")/module).rglob("*.swift"))
    obj = build/(module+".o")
    if module!="WEFormat": deps = [build/"WEFormat.o"]
    else: deps=[]
    if needs(obj,inputs+deps) or not (build/(module+".swiftmodule")).exists():
        run("xcrun","swiftc","-target",target,"-swift-version","6","-O","-whole-module-optimization","-I",build,
            "-module-name",module,"-emit-object","-o",obj,"-emit-module","-emit-module-path",build/(module+".swiftmodule"),*inputs)
def shaders():
    src = Path("Vendor/ShaderToolchain")
    sources = [p for p in sorted(src.rglob("*.cpp")) if p.name!="stub.cpp"]
    headers = list(src.rglob("*.h"))+list(src.rglob("*.hpp"))
    def compilecpp(f):
        ident = f.relative_to(src).parts[0]
        o = build/(str(f.relative_to(src)).replace("/","_")+".o")
        if needs(o,[f,*headers]):
            args = ["-std=c++17","-target",target,"-O2","-DNDEBUG","-w","-I",src/"glslang","-I",src/"SPIRV-Cross","-I",src/"Sources/ShaderToolchain/include"]
            if ident!="SPIRV-Cross":args+=["-DENABLE_SPIRV=1","-DENABLE_OPT=0","-DGLSLANG_OSINCLUDE_UNIX"]
            if ident!="glslang":args+=["-DSPIRV_CROSS_SPV_HEADER_NAMESPACE_OVERRIDE=spvc_spv"]
            run("xcrun","clang++",*args,"-c",f,"-o",o)
        return o
    with futures.ThreadPoolExecutor(max_workers=5) as pool:
        objs=list(pool.map(compilecpp,sources))
    if needs(build/"libTools.a",objs): run("xcrun","libtool","-static","-o",build/"libTools.a", *objs)
def metal():
    root=Path(os.getenv("METAL_BIN","/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin"))
    if not (root/'metal').exists():root=Path(subprocess.check_output(["xcrun","--find","metal"],text=True).strip()).parent
    sdk=next(iter(sorted((root/'../../../../../Platforms/MacOSX.platform/Developer/SDKs').glob("MacOSX.sdk"))),None)
    sdk=sdk or Path(subprocess.check_output(["xcrun","--show-sdk-path"],text=True).strip())
    metaldefs=sorted(Path("Metal").rglob("*.h"))
    def compilemetal(f):
        o=build/(f.stem+".air")
        if needs(o,[f,*metaldefs]):
            run(root/'metal','-isysroot',sdk,'-std=metal3.0','-mmacosx-version-min='+minimum,'-c',f,'-o',o)
        return o
    with futures.ThreadPoolExecutor(max_workers=4) as pool:
        air=list(pool.map(compilemetal,sorted(Path("Metal").rglob("*.metal"))))
    if needs(build/"default.metallib",air): run(root/"metallib", *air, "-o",build/"default.metallib")
def dependencies():
    swiftmodule("WEFormat")
    swiftmodule("OWESceneEditing")
def renderer():
    inputs=sorted(Path("Sources/SpacesRenderer").rglob("*.swift"))
    modules=[build/"OWESceneEditing.o", build/"WEFormat.o",build/"libTools.a"]
    out=build/"libSpacesRenderer.a"
    if not (build/"SpacesRenderer.swiftmodule").exists() or needs(out,inputs+modules+list(Path("Modules").rglob("*.*"))):
        run("xcrun","swiftc","-target",target,"-swift-version","6","-module-name","SpacesRenderer","-O","-num-threads","5","-whole-module-optimization",
            "-I",build,"-I","Modules","-emit-library","-static","-emit-module","-emit-module-path",build/"SpacesRenderer.swiftmodule",
            "-o",out,*inputs)
if __name__=="__main__":
    if len(sys.argv)>1:
        for action in sys.argv[1:]: globals()[action]()
    else:
        dependencies()
        shaders()
        metal()
        renderer()
