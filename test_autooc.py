import tempfile, pathlib, plistlib, subprocess, sys, json, struct
from pathlib import Path
import autooc_core as c
def write(p,x):
    p.parent.mkdir(parents=True,exist_ok=True)
    with p.open("wb") as f: plistlib.dump(x,f)
def kext(p,i,deps={}):
    write(p/"Contents/Info.plist",{"CFBundleIdentifier":i,"CFBundleVersion":"1","OSBundleLibraries":deps})
def aml(p):
    b=bytearray(struct.pack("<4sIBB6s8sI4sI",b"SSDT",36,2,0,b"ILYA  ",b"AUTOOC  ",1,b"TEST",1))
    b[9]=(-sum(b))%256;p.write_bytes(b)
with tempfile.TemporaryDirectory() as t:
    root=Path(t);e=root/"EFI";(e/"OC/Kexts").mkdir(parents=True);(e/"OC/ACPI").mkdir()
    cfg={"Kernel":{"Add":[]},"ACPI":{"Add":[]},"DeviceProperties":{"Add":{}},"NVRAM":{"Add":{"ABC":{"sentinel":"keep"}}}}
    write(e/"OC/config.plist",cfg)
    src=root/"sources";src.mkdir(); a=src/"B.kext";b=src/"A.kext"
    kext(a,"test.B",{"test.A":"1"});kext(b,"test.A")
    acpi=root/"SSDT-TEST.aml";aml(acpi)
    script=str(Path(c.__file__).resolve())
    args=["--efi",str(e),"--out",str(root),"--kext",str(a),"--kext",str(b),"--aml",str(acpi),"--path","PciRoot(0x0)/Pci(0x1,0x0)","--key","test","--type","Data","--value","0102"]
    for op in ("preview","build"):
        r=subprocess.run([sys.executable,script,op,*args],capture_output=True,text=True,check=True)
        o=json.loads(r.stdout);assert o["order"]==["A.kext","B.kext"]
        if op=="build":
            n=Path(o["output"]);new=c.plist(n/"OC/config.plist")
            assert new["DeviceProperties"]["Add"]["PciRoot(0x0)/Pci(0x1,0x0)"]["test"]==b"\x01\x02"
            assert new["NVRAM"]==cfg["NVRAM"]
            assert (n/"OC/ACPI/SSDT-TEST.aml").is_file()
            assert (n/"OC/Kexts/B.kext/Contents/Info.plist").is_file()
            assert c.plist(e/"OC/config.plist")==cfg
    r=subprocess.run([sys.executable,script,"preview","--efi",str(e),"--kext",str(a)],capture_output=True,text=True)
    assert r.returncode==1 and "зависимости" in r.stderr
    bad=root/"bad.aml";bad.write_bytes(b"bad")
    r=subprocess.run([sys.executable,script,"preview","--efi",str(e),"--aml",str(bad)],capture_output=True,text=True)
    assert r.returncode==1
    print("PASS: preview, build, dependency order, AML checksum, DeviceProperties, original EFI unchanged, missing deps rejected, bad AML rejected")
