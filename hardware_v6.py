#!/usr/bin/env python3
"""Read-only hardware inventory for AutoOC. Never modifies EFI or I/O registry."""
import json, plistlib, subprocess, re, sys, platform

IOREG='/usr/sbin/ioreg'
def run(*a):
    return subprocess.check_output(a, stderr=subprocess.PIPE,timeout=20)
def io(*args):
    return plistlib.loads(run(IOREG,*args))
def number(v):
    if isinstance(v, bytes): return int.from_bytes(v[:4],'little')
    return v if isinstance(v,int) else None
def desc(v):
    if isinstance(v, bytes):
        return v.split(b'\0')[0].decode('utf-8','replace')
    return str(v) if v is not None else ''
def arm_host():
    try: return run('/usr/sbin/sysctl','-n','hw.optional.arm64').strip()==b'1'
    except Exception: return platform.machine() in ('arm64','aarch64')
def walk(data,parents=()):
    for node in (data if isinstance(data,list) else [data]):
        if not isinstance(node,dict):continue
        name=desc(node.get('IORegistryEntryName'))
        loc=desc(node.get('IORegistryEntryLocation'))
        point=(name+'@'+loc) if loc else name
        path=parents+(point,)
        yield node,path
        yield from walk(node.get('IORegistryEntryChildren',[]),path)
def root_uids(acpi):
    roots={}
    for n,_ in walk(acpi):
        if desc(n.get('name')) not in ('PNP0A03','PNP0A08'): continue
        path=desc(n.get('acpi-path')); uid=n.get('_UID')
        if isinstance(uid,str) and re.fullmatch(r'(?:0x[0-9a-fA-F]+|[0-9]+)',uid):
            uid=int(uid,16) if uid.startswith('0x') else int(uid,10)
        if isinstance(uid,int) and 0<=uid<=0xffffffff and path:
            roots[path]=uid
        elif isinstance(uid,bytes) and len(uid) in (1,2,4,8) and int.from_bytes(uid,'little')<=0xffffffff and path:
            roots[path]=int.from_bytes(uid,'little')
    return roots
DEBUG=re.compile(r'^(\d+):(\d+):(\d+)(?:\((\d+):(\d+)\))?$')
def bdf(rec):
    m=DEBUG.fullmatch(desc(rec.get('pcidebug')))
    return tuple(int(x) if x is not None else None for x in m.groups()) if m else None
def pci_paths(records, roots):
    # Derive only from _UID of real PCI root, confirmed bridge hierarchy and pcidebug.
    # ACPI aliases on non-PCI objects are never interpreted as addresses.
    by_acpi={desc(r.get('acpi-path')):r for r in records if r.get('acpi-path')}
    known={}
    for r in records:
        ap=desc(r.get('acpi-path')); dbg=bdf(r)
        if not ap or not dbg:continue
        for rp,uid in roots.items():
            if not ap.startswith(rp+'/'):continue
            bits=ap[len(rp)+1:].split('/'); path='PciRoot(0x%x)'%uid
            good=True
            for i,seg in enumerate(bits):
                current=rp+'/'+ '/'.join(bits[:i+1]); entry=by_acpi.get(current)
                if entry is None or bdf(entry) is None:
                    good=False;break
                _,d,f,*_=bdf(entry)
                m=re.search(r'@([0-9a-fA-F]+)$',seg)
                if not m or int(m.group(1),16)!=(d<<16)|f or d>31 or f>7:
                    good=False;break
                if i<len(bits)-1 and (number(entry.get('class-code')) or 0)>>8!=0x0604:
                    good=False;break
                path+='/Pci(0x%x,0x%x)'%(d,f)
            if good:known[r.get('IORegistryEntryID')]=path
    # Devices without ACPI node may still have unique verified upstream bridge.
    for _ in range(len(records)):
        changed=False
        for r in records:
            key=r.get('IORegistryEntryID'); dbg=bdf(r)
            if key is None or key in known or not dbg:continue
            bus,d,f,*_=dbg
            if bus==0 or d>31 or f>7:continue
            parents=[q for q in records if bdf(q) and bdf(q)[3]==bus and (number(q.get('class-code')) or 0)>>8==0x0604]
            if len(parents)==1 and parents[0].get('IORegistryEntryID') in known:
                known[key]=known[parents[0]['IORegistryEntryID']]+'/Pci(0x%x,0x%x)'%(d,f);changed=True
        if not changed:break
    return known
NAMES={
(0x8086,0x2723):'Intel Wi-Fi 6 AX200',(0x8086,0x2725):'Intel Wi-Fi 6E AX210',
(0x8086,0x15d9):'Intel Thunderbolt 3 Alpine Ridge NHI',(0x8086,0x15da):'Intel Thunderbolt 3 Alpine Ridge PCIe Bridge',
(0x8086,0x15d7):'Intel I219 Ethernet',(0x8086,0x15b7):'Intel I219 Ethernet',(0x8086,0x15b8):'Intel I219 Ethernet',
(0x8086,0x9d2f):'Intel USB 3.0 xHCI',(0x8086,0x9d70):'Intel HD Audio',
(0x10ec,0x525a):'Realtek PCIe Card Reader',(0x10de,0x1c82):'NVIDIA GeForce GTX 1050 Ti',
(0x10ec,0x8168):'Realtek RTL8111/8168 Ethernet',(0x10ec,0x8125):'Realtek RTL8125 Ethernet',
(0x8087,0x0029):'Intel AX200 Bluetooth',(0x8087,0x0032):'Intel AX210 Bluetooth'}
VENDOR={0x8086:'Intel',0x8087:'Intel',0x10ec:'Realtek',0x10de:'NVIDIA',0x1002:'AMD',0x14e4:'Broadcom',0x106b:'Apple',0x1b21:'ASMedia',0x1022:'AMD'}
CLASSES={0x0106:'SATA/AHCI',0x0108:'NVMe',0x0200:'Ethernet',0x0280:'Network controller',0x0300:'GPU/display',0x0302:'GPU',0x0403:'HD Audio',0x0600:'Host bridge',0x0601:'LPC/ISA bridge',0x0604:'PCIe bridge',0x0c03:'USB controller',0x0c05:'SMBus',0x1180:'System controller'}
def opt(name,detail,url=''):
    return {'name':name,'detail':detail,'url':url}
def group(name,*options):
    return {'name':name,'options':list(options)}
def recs(v,d,c,arm,usb=False):
    if arm:return []
    if (v,d) in ((0x8086,0x2723),(0x8086,0x2725)):
        return [group('Wi-Fi — выберите только один вариант',
            opt('itlwm.kext','Wi-Fi через HeliPort; проверить поддержку macOS.','https://github.com/OpenIntelWireless/itlwm/releases'),
            opt('AirportItlwm.kext','Нативный интерфейс Wi-Fi, поддержка зависит от конкретной версии macOS.','https://github.com/OpenIntelWireless/itlwm/releases'),
            opt('ForbiddenItlwm.kext','Альтернативный экспериментальный драйвер; только для поддерживаемой сборки macOS.')),
            group('Bluetooth — комплект, если USB-устройство подтверждено',
            opt('IntelBluetoothFirmware.kext','Прошивка Intel Bluetooth; отдельное USB-устройство.','https://github.com/OpenIntelWireless/IntelBluetoothFirmware/releases'),
            opt('IntelBTPatcher.kext','Исправления стека Intel Bluetooth — проверить совместимость с версией macOS.','https://github.com/OpenIntelWireless/IntelBluetoothFirmware/releases'),
            opt('BlueToolFixup.kext','Для соответствующих новых версий macOS; требуется Lilu.','https://github.com/acidanthera/BrcmPatchRAM/releases'))]
    if usb and (v,d) in ((0x8087,0x0029),(0x8087,0x0032)):
        return [group('Intel Bluetooth — совместимые компоненты',
            opt('IntelBluetoothFirmware.kext','Поддержка прошивки.','https://github.com/OpenIntelWireless/IntelBluetoothFirmware/releases'),
            opt('IntelBTPatcher.kext','Патчер Intel Bluetooth; проверить целевую macOS.','https://github.com/OpenIntelWireless/IntelBluetoothFirmware/releases'),
            opt('BlueToolFixup.kext','Проверить требования версии macOS и Lilu.','https://github.com/acidanthera/BrcmPatchRAM/releases'))]
    if usb:return []
    cc=c>>8
    if v==0x8086 and d in {0x15b7,0x15b8,0x15d7,0x15d8,0x15bb,0x15bc,0x15bd,0x15be}:
        return [group('Ethernet',opt('IntelMausi.kext','Проверить ID контроллера и целевую версию macOS.','https://github.com/acidanthera/IntelMausi/releases'))]
    if v==0x10ec and d in (0x8161,0x8168,0x8169):
        return [group('Ethernet',opt('RealtekRTL8111.kext','Проверить поддержку конкретной ревизии чипа.','https://github.com/Mieze/RTL8111_driver_for_OS_X/releases'))]
    if v==0x10ec and d==0x8125:
        return [group('Ethernet',opt('LucyRTL8125Ethernet.kext','Проверить поддержку конкретной ревизии чипа.','https://github.com/Mieze/LucyRTL8125Ethernet/releases'))]
    if cc==0x0403:
        return [group('Audio — выберите один вариант',opt('AppleALC.kext','Требует Lilu и подходящий layout-id для аудиокодека.','https://github.com/acidanthera/AppleALC/releases'),opt('VoodooHDA.kext','Альтернатива; не сочетать с AppleALC автоматически.'))]
    if cc in (0x0300,0x0302):
        if v==0x10de:return [group('NVIDIA',opt('','Нативная поддержка зависит от поколения GPU и версии macOS; не устанавливать экспериментальные драйверы автоматически.'))]
        return [group('Graphics',opt('WhateverGreen.kext','Требуется Lilu; совместимость зависит от GPU и macOS, это не универсальный драйвер.','https://github.com/acidanthera/WhateverGreen/releases'))]
    if cc==0x0c03:return [group('USB',opt('USBToolBox.kext','Карта портов нужна именно для этого компьютера.','https://github.com/USBToolBox/kext/releases'),opt('UTBMap.kext','Сгенерируйте карту портов для своего компьютера; чужая не подходит.'))]
    if v==0x10ec and d==0x525a:return [group('Card Reader',opt('RealtekCardReader.kext','Проверить модель и версию macOS.','https://github.com/0xFireWolf/RealtekCardReader/releases'))]
    if cc==0x0108:return [group('Storage',opt('NVMeFix.kext','Опционально при проблемах питания NVMe; требует Lilu.','https://github.com/acidanthera/NVMeFix/releases'))]
    if v==0x8086 and d in (0x15d9,0x15da):return [group('Thunderbolt',opt('','Проверить поддержку контроллера, настройки BIOS и ACPI. Не использовать чужие SSDT.'))]
    return []
def entry(kind,title,sub,properties,groups=None):
    return {'kind':kind,'name':title,'summary':sub,'properties': [{'name':k,'value':str(v)} for k,v in properties if v not in (None,'')],'groups':groups or []}
def pci_scan(records, roots, arm):
    paths=pci_paths(records,roots) if not arm else {};out=[]
    for r in records:
        v=number(r.get('vendor-id')); d=number(r.get('device-id')); c=number(r.get('class-code'))
        if v is None or d is None:continue
        c=c or 0;name=desc(r.get('model')) or NAMES.get((v,d)) or CLASSES.get(c>>8) or desc(r.get('IORegistryEntryName')) or 'PCI device'
        if not desc(r.get('model')) and (v,d) not in NAMES and v in VENDOR:name=VENDOR[v]+' '+name
        groups=recs(v,d,c,arm)
        props=[('PCI vendor:device',f'{v:04X}:{d:04X}'),('Class code',f'{c:06X}'),('PCI bus:device:function',desc(r.get('pcidebug'))),
            ('OpenCore DeviceProperties',paths.get(r.get('IORegistryEntryID'),'Не определён; проверьте через gfxutil.')),
            ('ACPI',desc(r.get('acpi-path'))),('IORegistry',desc(r.get('IORegistryEntryName'))),
            ('Subsystem vendor',hex(number(r.get('subsystem-vendor-id')) or 0)),('Subsystem',hex(number(r.get('subsystem-id')) or 0)),('Compatible',desc(r.get('compatible')))]
        out.append(entry('PCI',name,f'{v:04X}:{d:04X} • {CLASSES.get(c>>8,"PCI")}',props,groups))
    return out
def usb_scan(records,arm):
    out=[]
    for r in records:
        v=number(r.get('idVendor'));d=number(r.get('idProduct'))
        if v is None or d is None:continue
        name=NAMES.get((v,d)) or desc(r.get('USB Product Name')) or desc(r.get('IORegistryEntryName')) or 'USB device'
        props=[('USB vendor:product',f'{v:04X}:{d:04X}'),('Manufacturer',desc(r.get('USB Vendor Name'))),('Location ID',hex(number(r.get('locationID')) or 0)),('Speed',number(r.get('Device Speed')))]
        out.append(entry('USB',name,f'{v:04X}:{d:04X} • USB',props,recs(v,d,0,arm,True)))
    return out
def acpi_scan(tree,arm):
    if arm:return []
    result=[]
    advice={
        'EC':'Проверить SSDT-EC-USBX; не дублировать уже исправленный EC.',
        'EC0':'Проверить SSDT-EC-USBX; не дублировать уже исправленный EC.',
        'ECDV':'Проверить SSDT-EC-USBX; не дублировать уже исправленный EC.',
        'CPU0':'SSDT-PLUG при необходимости; не дублировать имеющийся.',
        'PR00':'SSDT-PLUG при необходимости; не дублировать имеющийся.',
        'RTC':'SSDT-RTC только при реальной проблеме RTC/AWAC.',
        'AWAC':'SSDT-AWAC только при реальной проблеме RTC/AWAC.',
        'HPET':'SSDT-HPET только по фактическим IRQ-конфликтам.',
        'PNLF':'SSDT-PNLF нужен только для исправления подсветки.',
        'GFX0':'Проверить framebuffer и графическую совместимость.',
        'IGPU':'Проверить framebuffer и графическую совместимость.'}
    for r,path in walk(tree):
        if desc(r.get('IOObjectClass'))!='IOACPIPlatformDevice':continue
        name=desc(r.get('IORegistryEntryName'))
        if not name:continue
        groups=[group('ACPI',opt('',advice[name]))] if name in advice else []
        result.append(entry('ACPI',name,'ACPI • '+('/'.join(path[-3:])),[
            ('ACPI path',desc(r.get('acpi-path')) or '/'.join(path)),('HID',desc(r.get('name'))),
            ('_UID',desc(r.get('_UID'))),('Address',desc(r.get('IORegistryEntryLocation'))),('IORegistry class',desc(r.get('IOObjectClass')))],groups))
    return result
def scan(mode):
    arm=arm_host(); errors=[];notes=[];tree={}
    if not arm and mode in ('pci','acpi','all'):
        try:tree=io('-p','IOACPIPlane','-a','-l','-w0')
        except Exception as e:errors.append('ACPI: '+str(e))
    devices=[]
    if mode in ('pci','all'):
        try:devices.extend(pci_scan(io('-a','-r','-c','IOPCIDevice','-d','1','-l','-w0'),root_uids(tree),arm))
        except Exception as e:errors.append('PCI: '+str(e))
    if mode in ('usb','all'):
        try:devices.extend(usb_scan(io('-a','-r','-c','IOUSBHostDevice','-d','1','-l','-w0'),arm))
        except Exception as e:errors.append('USB: '+str(e))
    if mode in ('acpi','all'):
        devices.extend(acpi_scan(tree,arm))
        notes.append('ACPI показывает уже загруженные таблицы, а не оригинальные таблицы BIOS. SSDT автоматически не создаются.')
    if arm:notes.append('Apple Silicon: диагностика оборудования доступна, рекомендации x86 OpenCore/ACPI отключены. EFI для другого компьютера можно редактировать.')
    else:notes.append('Кексты — кандидаты для Hackintosh. Проверьте поддержку версии macOS. Ничего не установлено и EFI не изменена.')
    return {'architecture':'arm64' if arm else 'x86_64','devices':devices,'notes':notes,'errors':errors}
if __name__=='__main__':
    mode=sys.argv[1] if len(sys.argv)>1 else 'all'
    if mode not in ('pci','acpi','usb','all'):sys.exit('unknown scan mode')
    print(json.dumps(scan(mode),ensure_ascii=False))
