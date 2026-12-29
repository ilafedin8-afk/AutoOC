#!/usr/bin/env python3
"""AutoOC: copy-on-write EFI planner. Python stdlib only."""
import argparse, copy, datetime, json, os, pathlib, plistlib, re, shutil, struct, subprocess, sys
from pathlib import Path
class Invalid(Exception): pass
def fail(msg): raise Invalid(msg)
def plist(p):
    with open(p,"rb") as f: return plistlib.load(f)
def safe_rel(s):
    if not isinstance(s,str) or not s or "\\" in s or any(x in ("",".","..") for x in s.split("/")) or s.startswith("/"):
        fail("Небезопасный путь: "+str(s))
    return Path(s)
def beneath(root,p):
    if not p.resolve().is_relative_to(root.resolve()) or p.is_symlink(): fail("Ссылка вне папки: "+str(p))
    return p
def efi_root(path):
    p=Path(path).expanduser().resolve()
    for c in [p,p/"EFI"]:
        if (c/"OC/config.plist").is_file() and (c/"OC/Kexts").is_dir():
            for n in ["OC","OC/config.plist","OC/Kexts"]:
                beneath(c,c/n)
            return c
    fail("Выбери папку EFI с OC/config.plist и OC/Kexts.")
def kinfo(p):
    info=p/"Contents/Info.plist"
    if not info.is_file(): fail("Нет Contents/Info.plist: "+str(p))
    d=plist(info); i=d.get("CFBundleIdentifier"); exe=d.get("CFBundleExecutable","")
    if not isinstance(i,str) or not i: fail("Нет CFBundleIdentifier: "+str(p))
    executable=""
    if exe:
        if not isinstance(exe,str) or Path(exe).name!=exe: fail("Некорректный CFBundleExecutable: "+str(exe))
        executable="Contents/MacOS/"+exe
        if not (p/executable).is_file(): fail("Нет бинарника: "+str(p/executable))
    deps=d.get("OSBundleLibraries",{})
    if not isinstance(deps,dict): fail("Некорректный OSBundleLibraries: "+str(p))
    return {"id":i,"version":str(d.get("CFBundleVersion","?")),"deps":list(deps),"exe":executable}
def selected_kexts(p,rel=None):
    if p.suffix.lower()!=".kext" or not p.is_dir(): fail("Выберите .kext: "+str(p))
    rel=rel or p.name
    yield rel,p,kinfo(p)
    plugins=p/"Contents/PlugIns"
    if plugins.is_dir():
        for q in sorted(plugins.iterdir()):
            if q.suffix.lower()==".kext" and q.is_dir():
                yield from selected_kexts(q,rel+"/Contents/PlugIns/"+q.name)
def aml_info(p):
    b=p.read_bytes()
    if len(b)<36: fail("AML слишком короткий: "+p.name)
    sig,n,rev,checksum=struct.unpack_from("<4sIBB",b)
    if n!=len(b) or sum(b)%256: fail("Неверная длина либо checksum ACPI: "+p.name)
    return {"signature":sig.decode("ascii","replace"),"length":n,"oem":b[10:16].decode("ascii","replace").strip(),"table":b[16:24].decode("ascii","replace").strip(),"rev":rev}
def make_plan(e,kexts,amls,path="",key="",typ="Data",value=""):
    cfg=plist(e/"OC/config.plist")
    if not isinstance(cfg.get("Kernel",{}).get("Add"),list): fail("В config.plist нет Kernel → Add.")
    if not isinstance(cfg.get("ACPI",{}).get("Add"),list): fail("В config.plist нет ACPI → Add.")
    actions=[]; warnings=[]; copies=[]; chosen={}; maps={}; existing={}
    items=cfg["Kernel"]["Add"]
    for entry in items:
        rel=str(entry.get("BundlePath",""))
        if rel in existing: fail("Дубликат BundlePath: "+rel)
        safe_rel(rel); existing[rel]=entry
        if entry.get("Enabled"):
            p=beneath(e/"OC/Kexts",e/"OC/Kexts"/safe_rel(rel))
            if not p.is_dir(): fail("Включённый кекст отсутствует: "+rel)
            maps[rel]=kinfo(p)
    for src0 in kexts:
        src=Path(src0).expanduser().resolve()
        if src in [q for q,_,_ in copies]: continue
        if any(p.is_symlink() for p in src.rglob("*")): fail("Кекст содержит символические ссылки; проверь вручную: "+src.name)
        target=e/"OC/Kexts"/src.name
        beneath(e/"OC/Kexts",target)
        if target.exists() and kinfo(target)["id"]!=kinfo(src)["id"]: fail("Конфликт имён: "+src.name)
        copies.append((src,"Kexts",src.name))
        for rel,p,meta in selected_kexts(src):
            if rel in chosen: fail("Два выбранных кекста с одним путём: "+rel)
            chosen[rel]=meta
            if rel in existing:
                entry=existing[rel]
                entry["Enabled"]=True
                entry["ExecutablePath"]=meta["exe"]
                entry["PlistPath"]="Contents/Info.plist"
                actions.append("Обновить "+rel+" ("+meta["version"]+")")
            else:
                entry={"Arch":"Any","BundlePath":rel,"Comment":meta["id"]+" "+meta["version"],"Enabled":True,"ExecutablePath":meta["exe"],"MaxKernel":"","MinKernel":"","PlistPath":"Contents/Info.plist"}
                items.append(entry); existing[rel]=entry
                actions.append("Добавить "+rel+" ("+meta["version"]+")")
            maps[rel]=meta
    # Stable dependency order of enabled entries; disabled entries remain in their original slots.
    ids={}
    for rel,meta in maps.items():
        i=meta["id"]
        if i in ids: fail("Два включённых кекста имеют одинаковый ID: "+i)
        ids[i]=rel
    deps={}
    for rel,meta in maps.items():
        ds=set()
        for i in meta["deps"]:
            if i in ids:
                if ids[i]!=rel: ds.add(ids[i])
            elif not i.startswith("com.apple."):
                msg=rel+" требует "+i
                if rel in chosen: fail("Не хватает зависимости: "+msg)
                warnings.append("Исходная EFI: "+msg)
        if "/Contents/PlugIns/" in rel:
            parent=rel.rsplit("/Contents/PlugIns/",1)[0]
            if parent in maps: ds.add(parent)
            else: warnings.append("Плагин без включённого родителя: "+rel)
        deps[rel]=ds
    enabled=[x["BundlePath"] for x in items if x.get("Enabled")]
    order=[]; remaining=list(enabled)
    while remaining:
        nxt=next((x for x in remaining if deps[x].issubset(order)),None)
        if nxt is None: fail("Циклические зависимости: "+", ".join(remaining))
        order.append(nxt); remaining.remove(nxt)
    iterator=iter(order)
    cfg["Kernel"]["Add"]=[existing[next(iterator)] if x.get("Enabled") else x for x in items]
    if order!=enabled: actions.append("Порядок Kernel/Add скорректирован по зависимостям.")
    aentries=cfg["ACPI"]["Add"]
    amap={x.get("Path"):x for x in aentries}
    for path0 in amls:
        p=Path(path0).expanduser().resolve(); meta=aml_info(p)
        if p.suffix.lower()!=".aml" or meta["signature"]!="SSDT": fail("Автоматически добавляются только SSDT .aml: "+p.name)
        beneath(e/"OC/ACPI",e/"OC/ACPI"/p.name)
        if (e/"OC/ACPI"/p.name).exists() and (e/"OC/ACPI"/p.name).read_bytes()!=p.read_bytes():
            fail("Конфликт SSDT: "+p.name)
        copies.append((p,"ACPI",p.name))
        if p.name not in amap: aentries.append({"Comment":meta["oem"]+" "+meta["table"],"Enabled":True,"Path":p.name})
        else: amap[p.name]["Enabled"]=True
        actions.append("ACPI: добавить "+p.name+" ("+meta["table"]+")")
    acpi=[]
    for a in aentries:
        name=a.get("Path","")
        safe_rel(name)
        p=e/"OC/ACPI"/name
        if any(x[1]=="ACPI" and x[2]==name for x in copies): continue
        if p.is_file():
            try: acpi.append(name+": "+aml_info(p)["signature"]+" / "+aml_info(p)["table"])
            except Invalid as exc: warnings.append(str(exc))
        elif a.get("Enabled"): warnings.append("ACPI-файл отсутствует: "+name)
    if any([path,key,value]):
        if not re.fullmatch(r"PciRoot\(0x[0-9a-fA-F]+\)(?:/Pci\(0x[0-9a-fA-F]+,0x[0-9a-fA-F]+\))+",path): fail("Нужен проверенный полный путь PciRoot(...)/Pci(...,...).")
        if not key.strip(): fail("Введите имя DeviceProperty.")
        if typ=="Data":
            v=re.sub(r"\s+","",value)
            if len(v)%2 or not re.fullmatch(r"[0-9a-fA-F]*",v): fail("Data должно быть шестнадцатеричными байтами.")
            v=bytes.fromhex(v)
        elif typ=="Number": v=int(value,0)
        elif typ=="Boolean":
            if value.lower() not in ("true","false"): fail("Boolean: true или false")
            v=value.lower()=="true"
        else: v=value
        d=cfg.setdefault("DeviceProperties",{}).setdefault("Add",{}).setdefault(path,{})
        d[key]=v
        actions.append("DeviceProperties: "+path+" → "+key+" ("+typ+")")
    report={"actions":actions,"warnings":warnings,"order":order,"acpi":acpi}
    return cfg,copies,report
def build(e,cfg,copies,out):
    dstparent=Path(out).expanduser().resolve()
    if not dstparent.is_dir(): fail("Выберите существующую папку результата.")
    if dstparent.is_relative_to(e): fail("Папка результата не должна находиться внутри исходной EFI.")
    dest=dstparent/("AutoOC-"+datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    dest.mkdir()
    try:
        dst=dest/"EFI"
        shutil.copytree(e,dst,symlinks=True)
        for src,kind,name in copies:
            parent=dst/"OC"/kind
            beneath(dst,parent)
            parent.mkdir(exist_ok=True)
            p=beneath(dst,parent/name)
            if src.is_dir():
                if p.exists(): shutil.rmtree(p)
                shutil.copytree(src,p,symlinks=True)
            else: shutil.copy2(src,p)
        cfgpath=beneath(dst,dst/"OC/config.plist")
        tmp=cfgpath.with_suffix(".autooc.tmp")
        with open(tmp,"xb") as f: plistlib.dump(cfg,f,sort_keys=False)
        os.replace(tmp,cfgpath)
        with open(dest/"AUTOOC-REPORT.txt","w",encoding="utf-8") as f:
            f.write("Копия EFI; оригинал не изменён. Перед загрузкой проверьте соответствующим ocvalidate.\n")
        return str(dst)
    except Exception:
        shutil.rmtree(dest)
        raise

CATALOG={
 "Hackintool":"benbaker76/Hackintool", "Macs Fan Control":"crystalidea/macs-fan-control", "OCAT":"ic005k/OCAuxiliaryTools", "OpenCore Legacy Patcher":"dortania/OpenCore-Legacy-Patcher",
 "OpenCore":"acidanthera/OpenCorePkg","Lilu":"acidanthera/Lilu",
 "VirtualSMC":"acidanthera/VirtualSMC","WhateverGreen":"acidanthera/WhateverGreen",
 "IntelMausi":"acidanthera/IntelMausi","AppleALC":"acidanthera/AppleALC",
 "IntelBluetoothFirmware":"OpenIntelWireless/IntelBluetoothFirmware","gfxutil":"acidanthera/gfxutil",
 "MaciASL":"acidanthera/MaciASL"
}
def download(tool,out):
    import urllib.request, hashlib
    if tool not in CATALOG: fail("Неизвестный официальный источник.")
    folder=Path(out).expanduser().resolve()
    if not folder.is_dir(): fail("Укажите папку загрузки.")
    repo=CATALOG[tool]
    request=urllib.request.Request("https://api.github.com/repos/"+repo+"/releases/latest",headers={"User-Agent":"AutoOC/0.2","Accept":"application/vnd.github+json"})
    with urllib.request.urlopen(request,timeout=45) as f: release=json.load(f)
    assets=[a for a in release.get("assets",[]) if a.get("name","").lower().endswith((".zip",".dmg",".pkg")) and "debug" not in a["name"].lower()]
    if tool=="Macs Fan Control": assets=[a for a in assets if a["name"].lower()=="macsfancontrol.zip"] or [a for a in assets if "macsfancontrol" in a["name"].lower() and "win" not in a["name"].lower() and "legacy" not in a["name"].lower() and "10.12" not in a["name"].lower()]
    if tool=="OCAT": assets=[a for a in assets if "mac" in a["name"].lower() and "win" not in a["name"].lower()]
    if tool=="OpenCore Legacy Patcher": assets=[a for a in assets if a["name"]=="OpenCore-Patcher.pkg"]
    if tool=="Hackintool": assets=[a for a in assets if a["name"].lower()=="hackintool.zip"] or assets
    preferred=[a for a in assets if "release" in a["name"].lower()]
    assets=preferred or assets
    if len(assets)!=1: fail("Нужно выбрать архив вручную: https://github.com/"+repo+"/releases/latest")
    a=assets[0];name=a["name"]
    if Path(name).name!=name: fail("Некорректное имя архива.")
    u=a["browser_download_url"]
    if not u.lower().startswith(("https://github.com/"+repo+"/releases/download/").lower()): fail("Неожиданный источник.")
    target=folder/name
    if target.exists(): fail("Файл уже есть: "+str(target))
    digest=hashlib.sha256(); tmp=folder/(name+".autooc.partial")
    try:
        with urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"AutoOC/0.2"}),timeout=120) as response,tmp.open("xb") as f:
            while True:
                chunk=response.read(1024*1024)
                if not chunk:break
                f.write(chunk);digest.update(chunk)
        actual=digest.hexdigest()
        expected=a.get("digest")
        if expected and expected!="sha256:"+actual: fail("Ошибка SHA256 загрузки.")
        if tmp.stat().st_size != a.get("size",tmp.stat().st_size): fail("Размер файла не совпадает.")
        os.rename(tmp,target)
        return {"actions":["Скачан архив "+name+" "+str(release.get("tag_name","")),"SHA256: "+actual, "Сверено с GitHub" if expected else "GitHub не опубликовал ожидаемый хеш: вычисленный хеш не подтверждает подлинность."],"downloaded":str(target)}
    except Exception:
        if tmp.exists(): tmp.unlink()
        raise

def recommend(records,acpi_names,folder=None):
    devices=set(); classes=set()
    for rec in records:
        def n(k):
            v=rec.get(k)
            return int.from_bytes(v[:4],"little") if isinstance(v,bytes) else v
        v,d,cl=n("vendor-id"),n("device-id"),n("class-code")
        if isinstance(v,int) and isinstance(d,int):
            devices.add((v,d)); classes.add((v,cl))
    rules=[("Lilu",["Lilu.kext"],"Базовый патчер (нужен для многих кекстов).",True),
           ("VirtualSMC",["VirtualSMC.kext"],"Эмуляция SMC; не сочетать с FakeSMC.",True)]
    if any(v==0x8086 and (cl or 0)>>16==3 for v,cl in classes):
        rules.append(("Графика Intel",["WhateverGreen.kext"],"Проверь поколение GPU и macOS, для старой графики может понадобиться root patch.",False))
    if (0x8086,0x2723) in devices or (0x8086,0x2725) in devices:
        rules.append(("Intel AX200/AX210",["AirportItlwm.kext","ForbiddenItlwm.kext","itlwm.kext"],"Выбрать только один совместимый с версией macOS Wi-Fi-драйвер.",False))
    if any(v==0x8086 and d in {0x15b7,0x15b8,0x15d7,0x15d8,0x15bb,0x15bc,0x15bd,0x15be} for v,d in devices):
        rules.append(("Intel I219 Ethernet",["IntelMausi.kext"],"Обнаружен контроллер I219.",True))
    if any(v==0x10ec and d in {0x8161,0x8168,0x8169} for v,d in devices):
        rules.append(("Realtek Ethernet",["RealtekRTL8111.kext"],"Обнаружен RTL8111/8168/8169.",True))
    if (0x10ec,0x8125) in devices:
        rules.append(("Realtek 2.5GbE",["LucyRTL8125Ethernet.kext"],"Обнаружен RTL8125.",True))
    if any((cl or 0)>>8==0x0403 for _,cl in classes):
        rules.append(("HD Audio",["AppleALC.kext","VoodooHDA.kext"],"Проверить аудиокодек и версию macOS; не устанавливать оба одновременно.",False))
    if any((cl or 0)>>8==0x0c03 for _,cl in classes):
        rules.append(("USB",["USBToolBox.kext","UTBMap.kext","USBPorts.kext"],"USB-карта должна быть создана именно для этого компьютера.",False))
    if any(v==0x10de and (cl or 0)>>16==3 for v,cl in classes):
        rules.append(("NVIDIA",[],"Проверить модель и поколение: Metal-драйверы экспериментальные. Автоподбор запрещён без точной совместимости.",False))
    recommendations=[]; selected=[]; files={}
    if folder:
        base=Path(folder).expanduser().resolve()
        if not base.is_dir(): fail("Нет папки с кекстами.")
        for dirpath,dirs,_ in os.walk(base,followlinks=False):
            depth=len(Path(dirpath).relative_to(base).parts)
            if depth>5: dirs[:]=[];continue
            for name in list(dirs):
                if name.lower().endswith(".kext"):
                    dirs.remove(name); f=Path(dirpath)/name
                    if f.is_symlink(): continue
                    try: kinfo(f)
                    except Exception:continue
                    files.setdefault(name,[]).append(f)
            if sum(map(len,files.values()))>2000:break
    for label,names,note,select in rules:
        candidates=[p for name in names for p in files.get(name,[])]
        line=label+": "+(" / ".join(names) or "ручной выбор")+" — "+note
        if folder and select and len(candidates)==1:
            selected.append(str(candidates[0]));line+=" [подобран файл, требуется проверка]"
        elif folder and len(candidates)>1:line+=" [несколько вариантов; выбери вручную]"
        elif folder and names and not candidates:line+=" [нет в папке]"
        recommendations.append(line)
    ac=[]
    for group,names,msg in [
      ("EC",{"EC","EC0","H_EC","ECDV"},"Проверить SSDT-EC-USBX; уже активный EC может быть патчен."),
      ("CPU",{"CPU0","PR00","CP00","PR01"},"Проверить SSDT-PLUG и управление питанием, не дублировать."),
      ("RTC",{"RTC","RTC0","AWAC"},"Проверить RTC/AWAC только если есть проблема часов или загрузки."),
      ("IRQ",{"HPET","IPIC","TIMR"},"SSDT-HPET только по фактическим IRQ-конфликтам."),
      ("Подсветка",{"PNLF","GFX0","IGPU"},"PNLF нужен только если требуется исправление подсветки.")
    ]:
        found=sorted(names & acpi_names)
        ac.append(group+": "+(", ".join(found) if found else "не обнаружено")+" — "+msg)
    ac.append("IORegistry показывает уже загруженную ACPI, а не оригинальные таблицы BIOS. Готовые SSDT не генерируются вслепую.")
    return recommendations, ac, selected

def hardware(folder=None):
    def run(*a):
        r=subprocess.run(a,stdout=subprocess.PIPE,stderr=subprocess.PIPE,check=True)
        return r.stdout
    def number(v):
        if isinstance(v,bytes): return int.from_bytes(v[:4],"little")
        return v if isinstance(v,int) else None
    def desc(v):
        if isinstance(v,bytes): return v.split(b"\0")[0].decode("utf-8","replace")
        return str(v or "")
    records=plistlib.loads(run("/usr/sbin/ioreg","-a","-r","-c","IOPCIDevice","-d","1","-l","-w0"))
    pci=[]
    for rec in records:
        v=number(rec.get("vendor-id"));d=number(rec.get("device-id"));cl=number(rec.get("class-code"))
        if v is None or d is None: continue
        name=desc(rec.get("IORegistryEntryName")) or desc(rec.get("name"))
        vendor={0x8086:"Intel",0x10de:"NVIDIA",0x1002:"AMD",0x10ec:"Realtek",0x14e4:"Broadcom"}.get(v,"")
        acpi=desc(rec.get("acpi-path"))
        pci.append(f"{v:04X}:{d:04X}  {vendor} {name}  class={cl:06X}" + (f"  {acpi}" if acpi else "") if cl is not None else f"{v:04X}:{d:04X} {vendor} {name}")
    try:
        raw=run("/usr/sbin/ioreg","-p","IOACPIPlane","-w0").decode(errors="replace")
        names=set(re.findall(r"\+-o ([^ @<]+)",raw))
        acpi=sorted(names)
    except Exception as x: acpi=[str(x)];names=set()
    rec, ac, selected=recommend(records,names,folder)
    return {"pci":pci,"acpi":ac,"recommendations":rec,"selected":selected,"note":"Устройства этого компьютера. Подбор не проверяет работоспособность конкретной версии кекста; после выбора всегда нажмите Проверить."}


def graphics():
    import ctypes as C
    result=[]
    helper=Path(__file__).with_name("GraphicsProbe")
    try:
        r=subprocess.run([str(helper)],capture_output=True,text=True,timeout=30,check=True)
        for line in json.loads(r.stdout): result.append("Metal: "+line)
    except subprocess.TimeoutExpired:result.append("Metal: тест не завершился за 30 секунд.")
    except Exception as x:result.append("Metal: ошибка диагностики "+str(x))
    try:
        cl=C.CDLL("/System/Library/Frameworks/OpenCL.framework/OpenCL")
        P=C.c_void_p; U=C.c_uint; I=C.c_int; S=C.c_size_t
        cl.clGetPlatformIDs.argtypes=[U,C.POINTER(P),C.POINTER(U)];cl.clGetPlatformIDs.restype=I
        cl.clGetDeviceIDs.argtypes=[P,C.c_ulonglong,U,C.POINTER(P),C.POINTER(U)];cl.clGetDeviceIDs.restype=I
        cl.clGetDeviceInfo.argtypes=[P,U,S,P,C.POINTER(S)];cl.clGetDeviceInfo.restype=I
        n=U(0); status=cl.clGetPlatformIDs(0,None,C.byref(n))
        if status or not n.value:result.append("OpenCL: платформ не обнаружено.")
        else:
            platforms=(P*n.value)();cl.clGetPlatformIDs(n,platforms,None)
            def info(d,k):
                size=S(0)
                if cl.clGetDeviceInfo(d,k,0,None,C.byref(size)) or not size.value or size.value>65536:return ""
                b=C.create_string_buffer(size.value)
                if cl.clGetDeviceInfo(d,k,size,b,None):return ""
                return b.value.decode(errors="replace")
            found=0
            for plat in platforms:
                count=U(0)
                # CL_DEVICE_TYPE_GPU (not CPU)
                if cl.clGetDeviceIDs(plat,4,0,None,C.byref(count)) or not count.value:continue
                ds=(P*count.value)();cl.clGetDeviceIDs(plat,4,count,ds,None)
                for d in ds:result.append("OpenCL GPU: "+info(d,0x102B)+" / "+info(d,0x102C)+" — API доступен (перечисление).");found+=1
            if not found:result.append("OpenCL: GPU нет, возможно только CPU.")
    except Exception as x:result.append("OpenCL: не удалось проверить: "+str(x))
    vk=next((x for x in ["/usr/local/bin/vulkaninfo","/opt/homebrew/bin/vulkaninfo","/usr/bin/vulkaninfo"] if os.path.isfile(x) and os.access(x,os.X_OK)),None)
    if vk:
        try:
            r=subprocess.run([vk,"--summary"],capture_output=True,text=True,timeout=20,check=True)
            names=[line.strip() for line in r.stdout.splitlines() if "deviceName" in line or "Vulkan Instance Version" in line]
            result.extend(["Vulkan: "+x for x in names] or ["Vulkan: vulkaninfo завершился успешно."])
        except Exception as x:result.append("Vulkan: vulkaninfo завершился ошибкой: "+str(x))
    else:
        loader=next((x for x in ["/usr/local/lib/libvulkan.1.dylib","/opt/homebrew/lib/libvulkan.1.dylib","/Library/Frameworks/MoltenVK.framework"] if os.path.exists(x)),None)
        result.append("Vulkan: "+("найден "+loader+", устройство не проверено." if loader else "не найден стандартный Vulkan loader/vulkaninfo; нативного системного Vulkan у macOS нет."))
    result.append("DirectX: нативного API в macOS нет; трансляторы (Wine/DXVK/CrossOver) определяются отдельно.")
    result.append("Проверяется доступность API на этом Mac, а не API каждого чужого приложения.")
    return {"graphics":result}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("op",choices=["preview","build","hardware","download","graphics"])
    p.add_argument("--efi",default="");p.add_argument("--out",default="")
    p.add_argument("--kext",action="append",default=[]);p.add_argument("--aml",action="append",default=[])
    p.add_argument("--path",default="");p.add_argument("--key",default="");p.add_argument("--type",default="Data");p.add_argument("--value",default="")
    p.add_argument("--catalog",default="");p.add_argument("--tool",default="OpenCore")
    a=p.parse_args()
    try:
        if a.op=="graphics": print(json.dumps(graphics(),ensure_ascii=False,indent=2)); return 0
        if a.op=="hardware": print(json.dumps(hardware(a.catalog or None),ensure_ascii=False,indent=2)); return 0
        if a.op=="download": print(json.dumps(download(a.tool,a.out),ensure_ascii=False,indent=2)); return 0
        e=efi_root(a.efi)
        cfg,copies,report=make_plan(e,a.kext,a.aml,a.path,a.key,a.type,a.value)
        if a.op=="build":
            report["output"]=build(e,cfg,copies,a.out)
            out=Path(report["output"])
            if sys.platform=="darwin":
                r=subprocess.run(["/usr/bin/plutil","-lint",str(out/"OC/config.plist")],capture_output=True,text=True)
                if r.returncode: fail("Проверка plist: "+r.stdout+r.stderr)
                report["actions"].append("plutil: config.plist корректен.")
            report["warnings"].append("Для окончательной проверки схемы требуется ocvalidate соответствующей версии OpenCore.")
            (out.parent/"AUTOOC-REPORT.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
        print(json.dumps(report,ensure_ascii=False,indent=2));return 0
    except Exception as ex:
        print("ОШИБКА: "+str(ex),file=sys.stderr);return 1
if __name__=="__main__": sys.exit(main())
