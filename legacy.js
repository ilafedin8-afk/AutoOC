/* AutoOC legacy, ES5. All privileged tasks use the local native messaging bridge. */
(function(){
"use strict";
var by=function(id){return document.getElementById(id);};
var pending={},counter=0,active="efi",busy=false,language="auto",preferred=[],languageCode="ru";
var state={efi:"",out:"",kexts:[],amls:[],lastBuild:"",ready:false,devices:[],hardwareReport:"",diskReport:"",download:"",config:"",validator:"",xmlOriginal:"",report:"",reportOK:true};
function each(list,fn){Array.prototype.forEach.call(list,fn);}
function node(tag,text,className){var el=document.createElement(tag);if(text!==undefined&&text!==null)el.textContent=String(text);if(className)el.className=className;return el;}
function empty(el){while(el.firstChild)el.removeChild(el.firstChild);}
function show(el,yes){el.classList.toggle("hidden",!yes);}
function on(id,fn){by(id).addEventListener("click",fn);}
function t(str){var d=window.AUTOOC_LOCALIZATIONS||{};return (d[languageCode]&&d[languageCode][str])||(d.ru&&d.ru[str])||str;}
function msg(text,isBusy){var el=by("status");el.textContent=text?String(text):"";el.classList.toggle("busy",!!isBusy);}
function run(op,args,callback){
 var id=++counter;pending[id]=callback||function(){};
 try {window.webkit.messageHandlers.autooc.postMessage({id:id,op:op,args:args||{}});}
 catch(e){delete pending[id];(callback||function(){})(null,new Error("Native bridge недоступен: "+e.message));}
}
window.autoocResponse=function(id,result,error){
 var callback=pending[id];if(!callback)return;
 delete pending[id];callback(result,error||null);
};
function button(label,fn,primary){var b=node("button",t(label),primary?"primary":"");b.type="button";b.addEventListener("click",fn);return b;}
function textPath(el,path){el.removeAttribute("data-i18n");el.textContent=path||t("Не выбрана");if(!path)el.setAttribute("data-i18n","Не выбрана");}
function paths(result){if(Array.isArray(result))return result;if(result&&Array.isArray(result.paths))return result.paths;if(typeof result==="string")return[result];return [];}
function choose(kind,multiple,callback){run("choose",{kind:kind,multiple:!!multiple},function(r,e){if(e){msg(String(e));return;}var a=paths(r);if(a.length)callback(a);});}
function reveal(path){if(!path)return;run("reveal",{path:path},function(r,e){if(e)msg(String(e));});}
function openOfficial(url){run("openOfficial",{url:url},function(r,e){if(e)msg(String(e));});}
function fileName(path){return String(path).split("/").filter(function(v){return v.length;}).pop()||String(path);}
function selectTab(name){
 if(!by(name)||!by(name).classList.contains("panel"))return;
 active=name;each(document.querySelectorAll(".panel"),function(el){show(el,el.id===name);});
 each(document.querySelectorAll(".nav"),function(el){el.classList.toggle("selected",el.getAttribute("data-tab")===name);el.setAttribute("aria-selected",el.getAttribute("data-tab")===name?"true":"false");});
}
each(document.querySelectorAll(".nav"),function(el){el.addEventListener("click",function(){selectTab(el.getAttribute("data-tab"));});});
var swipeX=0,swipeY=0,lastWheel=0,lastSwipe=0;
window.addEventListener("wheel",function(e){
 var target=e.target,tag=target&&target.tagName;
 if(tag==="INPUT"||tag==="TEXTAREA"||(target&&target.isContentEditable))return;
 var now=Date.now();if(now-lastWheel>300){swipeX=0;swipeY=0;}lastWheel=now;
 swipeX+=e.deltaX||0;swipeY+=e.deltaY||0;
 if(Math.abs(swipeX)>48&&Math.abs(swipeX)>Math.abs(swipeY)*1.8&&now-lastSwipe>500){
  var tabs=["efi","hardware","downloads","advanced","disks","about"],current=document.querySelector(".nav.selected"),i=tabs.indexOf(current?current.getAttribute("data-tab"):"efi");
  selectTab(tabs[Math.max(0,Math.min(tabs.length-1,i+(swipeX>0?1:-1)))]);lastSwipe=now;swipeX=0;swipeY=0;if(e.cancelable)e.preventDefault();
 }
},{passive:false});

function changed(){state.ready=false;by("build").disabled=true;}
function setEFI(path){state.efi=path;textPath(by("efiPath"),path);changed();selectTab("efi");}
function listFiles(name,id) {
 var list=by(id);empty(list);each(state[name],function(path){
  var line=node("li",null,"file");line.appendChild(node("span",fileName(path)));line.title=path;
  line.appendChild(button("×",function(){if(busy)return;state[name]=state[name].filter(function(p){return p!==path;});listFiles(name,id);changed();}));list.appendChild(line);
 });
}
function appendFiles(kind,listID,items){each(items,function(p){if(state[kind].indexOf(p)===-1)state[kind].push(p);});listFiles(kind,listID);changed();}
on("chooseEFI",function(){if(!busy)choose("directory",false,function(a){setEFI(a[0]);});});
on("chooseOutput",function(){if(!busy)choose("directory",false,function(a){state.out=a[0];textPath(by("outputPath"),state.out);changed();});});
on("addKext",function(){if(!busy)choose("kext",true,function(a){appendFiles("kexts","kextList",a);});});
on("clearKext",function(){if(!busy){state.kexts=[];listFiles("kexts","kextList");changed();}});
on("addAML",function(){if(!busy)choose("aml",true,function(a){appendFiles("amls","amlList",a);});});
on("clearAML",function(){if(!busy){state.amls=[];listFiles("amls","amlList");changed();}});
each(["dpPath","dpKey","dpValue","dpType"],function(id){by(id).addEventListener("input",changed);by(id).addEventListener("change",changed);});
function resultText(value) {
 if(value===null||value===undefined)return "";
 if(typeof value==="string")return value;
 if(Array.isArray(value))return value.map(function(v){return typeof v==="string"?v:JSON.stringify(v,null,2);}).join("\n");
 var lines=[];
 Object.keys(value).forEach(function(key){
  var v=value[key], labels={actions:"ИЗМЕНЕНИЯ",order:"ПОРЯДОК KEXT",warnings:"ПРЕДУПРЕЖДЕНИЯ",note:"",notes:"",errors:"Ошибки",pci:"PCI",acpi:"ACPI",recommendations:"РЕКОМЕНДАЦИИ ПО КЕКСТАМ",graphics:"ГРАФИКА / API",output:"Результат",downloaded:"Файл"};
  var label=labels.hasOwnProperty(key)?labels[key]:key;
  if(Array.isArray(v)){if(v.length){if(label)lines.push(t(label));v.forEach(function(a){lines.push("• "+(typeof a==="string"?a:JSON.stringify(a,null,2)));});}}
  else if(v!==null&&v!==undefined){lines.push((label?t(label)+": ":"")+(typeof v==="object"?JSON.stringify(v,null,2):String(v)));}
 });
 return lines.join("\n")||t("Операция завершена");
}
function report(text,ok,present){
 state.report=resultText(text);state.reportOK=ok!==false;by("reportBody").textContent=state.report;
 by("reportState").textContent=t(state.reportOK?"Операция завершена":"Обнаружена ошибка");
 by("reportState").classList.toggle("error",!state.reportOK);
 if(present!==false)show(by("reportOverlay"),true);
}
function reportNow(value,error){report(error?String(error):value,!error,true);}
on("closeReport",function(){show(by("reportOverlay"),false);});
on("lastReport",function(){if(state.report){report(state.report,state.reportOK,true);}});
by("fontSize").addEventListener("input",function(){by("reportBody").style.fontSize=by("fontSize").value+"px";});
function exportReport(format){
 if(!state.report)return;
 run("export",{format:format,text:state.report,defaultName:"AutoOC-report."+format},function(r,e){if(e)msg(String(e));else if(r)msg("Отчёт сохранён: "+resultText(r));});
}
each(["TXT","MD","RTF"],function(fmt){on("export"+fmt,function(){exportReport(fmt.toLowerCase());});});
function core(args,callback){run("run",{backend:"core",arguments:args},callback);}
function startCore(op){
 if(busy)return;
 if(!state.efi){msg(t("Выбрать EFI"));return;}
 if(op==="build"&&(!state.ready||!state.out)){msg("Выберите папку результата и повторите проверку.");return;}
 // Native bridge independently confirms build.
 var args=[op,"--efi",state.efi];
 if(state.out)args.push("--out",state.out);
 state.kexts.forEach(function(p){args.push("--kext",p);});state.amls.forEach(function(p){args.push("--aml",p);});
 each([["--path","dpPath"],["--key","dpKey"],["--type","dpType"],["--value","dpValue"]],function(pair){args.push(pair[0],by(pair[1]).value);});
 busy=true;by("preview").disabled=true;by("build").disabled=true;msg(t("Проверяю…"),true);
 var snapshot=JSON.stringify(args.slice(1));
 core(args,function(result,error){
  busy=false;by("preview").disabled=false;msg(error?String(error):t("Операция завершена"));
  // Input may have changed during an asynchronous preview: require another preview.
  var now=[ "--efi",state.efi];if(state.out)now.push("--out",state.out);
  state.kexts.forEach(function(p){now.push("--kext",p);});state.amls.forEach(function(p){now.push("--aml",p);});
  each([["--path","dpPath"],["--key","dpKey"],["--type","dpType"],["--value","dpValue"]],function(pair){now.push(pair[0],by(pair[1]).value);});
  state.ready=!error&&JSON.stringify(now)===snapshot;
  by("build").disabled=!state.ready||!state.out;
  if(!error&&result&&result.output){state.lastBuild=result.output;by("revealBuild").disabled=false;}
  reportNow(result,error);
 });
}
on("preview",function(){startCore("preview");});on("build",function(){startCore("build");});on("revealBuild",function(){reveal(state.lastBuild);});
function hardware(mode){
 if(busy)return;busy=true;msg("Сканирование "+mode+"…",true);
 run("run",{backend:"hardware",arguments:[mode]},function(result,error){
  busy=false;msg(error?String(error):t("Операция завершена"));
  if(error){reportNow(null,error);return;}
  result=result||{};state.devices=result.devices||[];
  by("deviceNotes").textContent=[].concat(result.notes||[],result.errors||[]).join("\n");
  state.hardwareReport=resultText(result);by("deviceReport").disabled=false;renderDevices();
 });
}
each(document.querySelectorAll(".scan"),function(el){el.addEventListener("click",function(){hardware(el.getAttribute("data-mode"));});});
function recordHeader(d,actions){
 var head=node("div",null,"record-head"),title=node("div");title.appendChild(node("h3",d.name));title.appendChild(node("p",d.summary||"","muted"));head.appendChild(title);if(actions)head.appendChild(actions);return head;
}
function renderDevices(){
 var container=by("deviceList"),query=by("deviceSearch").value.toLowerCase();empty(container);
 state.devices.filter(function(d){return !query||JSON.stringify(d).toLowerCase().indexOf(query)!==-1;}).forEach(function(d){
  var row=node("div",null,"record"),details=node("div",null,"details hidden");
  var detailButton=button("Подробнее",function(){var open=details.classList.contains("hidden");show(details,open);detailButton.setAttribute("aria-expanded",open?"true":"false");});
  detailButton.setAttribute("aria-expanded","false");row.appendChild(recordHeader(d,detailButton));
  each(d.properties||[],function(p){var line=node("div",null,"prop");line.appendChild(node("span",p.name+":","name"));line.appendChild(node("span",p.value));details.appendChild(line);});
  each(d.groups||[],function(g){var wrap=node("div",null,"group");wrap.appendChild(node("h3",g.title||g.label||g.name||"Рекомендации"));
   each(g.options||g.items||[],function(o){var p=node("p");p.appendChild(node("b",o.name||o.kext||""));p.appendChild(node("span",(o.reason||o.note||o.description||o.detail||o.details)?" — "+(o.reason||o.note||o.description||o.detail||o.details):""));
    var url=o.url||o.link;if(url)p.appendChild(button("Официальный источник",function(){openOfficial(url);}));
    wrap.appendChild(p);});details.appendChild(wrap);
  });
  row.appendChild(details);if((d.groups||[]).length)row.appendChild(node("span","Рекомендации доступны в разделе «Подробнее».","muted"));container.appendChild(row);
 });
 if(!container.firstChild)container.appendChild(node("p",state.devices.length?"Нет совпадений":"Список устройств пуст. Нажмите кнопку сканирования.","muted"));
}
by("deviceSearch").addEventListener("input",renderDevices);
on("deviceReport",function(){report(state.hardwareReport,true,true);});
on("gpu",function(){if(busy)return;busy=true;msg("Проверка графики…",true);run("graphics",{},function(r,e){busy=false;msg(e?String(e):t("Операция завершена"));reportNow(r,e);});});
by("stressConsent").addEventListener("change",function(){by("stressRun").disabled=!by("stressConsent").checked;});
on("stressRun",function(){
 if(busy||!by("stressConsent").checked)return;
 var mode=by("stressMode").value, seconds=Number(by("stressSeconds").value);
 if(["cpu","gpu","memory"].indexOf(mode)<0||seconds<5||seconds>30||seconds!==Math.floor(seconds)) {msg("Выберите компонент и длительность 5–30 секунд.");return;}
 busy=true;by("stressRun").disabled=true;by("stressConsent").checked=false;msg("Стресс-тест "+mode+"…",true);
 run("stress",{mode:mode,seconds:seconds},function(r,e){busy=false;msg(e?String(e):t("Операция завершена"));reportNow(r,e);});
});
on("sleep",function(){if(busy)return;busy=true;msg("Диагностика сна…",true);run("sleep",{},function(r,e){busy=false;msg(e?String(e):t("Операция завершена"));reportNow(r,e);});});
on("sleepFix",function(){if(busy)return;var settings=[];each(document.querySelectorAll("#sleepChoices input:checked"),function(el){settings.push(el.value);});if(!settings.length){msg("Выберите хотя бы один параметр после диагностики сна.");return;}busy=true;msg("Создание скриптов сна и отката…",true);run("sleepFix",{settings:settings},function(r,e){busy=false;msg(e?String(e):t("Операция завершена"));reportNow(r,e);});});
on("autoKext",function(){if(busy)return;choose("directory",false,function(a){busy=true;msg("Подбор из локальной папки…",true);core(["hardware","--catalog",a[0]],function(r,e){busy=false;msg(e?String(e):t("Операция завершена"));if(!e&&r&&Array.isArray(r.selected))appendFiles("kexts","kextList",r.selected);reportNow(r,e);});});});
var downloadBusy=false,downloadEntry=null,downloadCandidates=[];
function downloadMessage(value,loading){var el=by("downloadStatus");el.textContent=String(value||"");el.classList.toggle("busy",!!loading);}
function catalogEntries(){return window.AUTOOC_CATALOG||[];}
function renderCatalog(){
 var container=by("catalogList"),q=by("catalogSearch").value.toLowerCase(),category=by("catalogType").value;empty(container);
 var labels={boot:"Загрузчик / OpenCore",kext:"Драйверы и кексты",tool:"Утилиты",site:"Рекомендуемые сайты"};
 var entries=catalogEntries();
 each(["boot","kext","tool","site"],function(kind){
  if(category!=="all"&&category!==kind)return;
  var matches=entries.filter(function(e){return e.kind===kind&&(!q||(e.name+" "+e.instruction).toLowerCase().indexOf(q)!==-1);});
  if(!matches.length)return;
  container.appendChild(node("h2",t(labels[kind])));
  each(matches,function(e){
   var row=node("div",null,"record"),head=node("div",null,"record-head"),title=node("div");
   title.appendChild(node("h3",e.name));title.appendChild(node("p",e.instruction,"muted"));title.appendChild(button("Официальный источник",function(){openOfficial(e.source);}));
   head.appendChild(title);var action=button(e.repo?"Скачать":"Открыть",function(){if(e.repo)fetchAssets(e);else openOfficial(e.source);});
   action.disabled=downloadBusy;head.appendChild(action);row.appendChild(head);container.appendChild(row);
  });
 });
 if(!container.firstChild)container.appendChild(node("p","Нет совпадений.","muted"));
}
by("catalogSearch").addEventListener("input",renderCatalog);by("catalogType").addEventListener("change",renderCatalog);
function candidates(list,e){
 return list.filter(function(a){
  var n=String(a.name||"").toLowerCase();
  if(!/\.(zip|dmg|pkg|tar\.gz)$/.test(n)||/debug|symbols|windows|linux|\.dsym/.test(n))return false;
  if(e.name==="Macs Fan Control")return n==="macsfancontrol.zip";
  if(e.name.indexOf("OCAT")>=0)return n.indexOf("mac")>=0;
  if(e.name==="OpenCore Legacy Patcher")return a.name==="OpenCore-Patcher.pkg";
  if(e.name==="USBToolBox mapping")return n.indexOf("macos")>=0;
  return true;
 });
}
function fetchAssets(e){
 if(downloadBusy)return;downloadEntry=e;downloadBusy=true;empty(by("assetList"));downloadMessage("Получаю список официальных файлов…",true);renderCatalog();
 run("listAssets",{repo:e.repo},function(r,error){
  downloadBusy=false;renderCatalog();
  if(error){downloadMessage(String(error));return;}
  var list=Array.isArray(r)?r:(r&&r.assets)||[];
  downloadCandidates=candidates(list,e);
  if(e.name==="Hackintool"&&downloadCandidates.some(function(a){return a.name.toLowerCase()==="hackintool.zip";}))downloadCandidates=downloadCandidates.filter(function(a){return a.name.toLowerCase()==="hackintool.zip";});
  var release=downloadCandidates.filter(function(a){return /release/i.test(a.name);});if(release.length===1)downloadCandidates=release;
  if(downloadCandidates.length===1){downloadAsset(downloadCandidates[0]);return;}
  if(!downloadCandidates.length){downloadMessage("Подходящего файла нет; выберите архив на официальной странице.");return;}
  downloadMessage("Выберите архив под целевую macOS");
  each(downloadCandidates,function(a){var div=node("div",null,"record");div.appendChild(node("span",a.name+" "));div.appendChild(button("Скачать",function(){downloadAsset(a);}));by("assetList").appendChild(div);});
 });
}
function downloadAsset(a){
 if(downloadBusy||!downloadEntry)return;downloadBusy=true;empty(by("assetList"));downloadMessage("Скачивание "+a.name+"…",true);renderCatalog();
 run("download",{repo:downloadEntry.repo,assetID:a.id||a.assetID},function(r,e){
  downloadBusy=false;renderCatalog();if(e){downloadMessage(String(e));reportNow(null,e);return;}
  state.download=(r&&(r.path||r.downloaded))||"";by("revealDownload").disabled=!state.download;downloadMessage(resultText(r));report(r,true,false);
 });
}
on("revealDownload",function(){reveal(state.download);});
function updateValidate(){by("validateConfig").disabled=!(state.config&&state.validator);}
on("openConfig",function(){choose("config",false,function(a){
 run("plistRead",{path:a[0]},function(r,e){if(e){reportNow(null,e);return;}var xml=typeof r==="string"?r:(r&&r.xml)||"";state.config=a[0];state.xmlOriginal=xml;by("xmlEditor").value=xml;by("xmlEditor").disabled=false;by("saveConfig").disabled=false;textPath(by("configPath"),state.config);updateValidate();});
});});
on("saveConfig",function(){
 if(!state.config)return;
 run("plistCopy",{xml:by("xmlEditor").value,defaultName:"config-AutoOC.plist"},function(r,e){if(e){reportNow(null,e);return;}var a=paths(r);var path=(r&&r.path)||a[0];if(path){state.config=path;state.xmlOriginal=by("xmlEditor").value;textPath(by("configPath"),path);updateValidate();msg("Копия сохранена: "+path);}});
});
by("jumpSection").addEventListener("change",function(){var v=by("jumpSection").value,s=by("xmlEditor"),idx=s.value.indexOf("<key>"+v+"</key>");if(v&&idx>=0){s.focus();s.setSelectionRange(idx,idx+v.length+11);s.scrollTop=s.scrollHeight*(idx/Math.max(1,s.value.length));}});
on("pickValidator",function(){choose("file",false,function(a){if(fileName(a[0])!=="ocvalidate"){msg("Выберите файл ocvalidate");return;}state.validator=a[0];textPath(by("validatorPath"),state.validator);updateValidate();});});
on("validateConfig",function(){
 if(!state.config||!state.validator)return;
 if(by("xmlEditor").value!==state.xmlOriginal){msg("Сохраните копию config.plist перед проверкой изменений.");return;}
 msg("ocvalidate…",true);run("ocvalidate",{validator:state.validator,config:state.config},function(r,e){msg(e?String(e):t("Операция завершена"));if(!e&&r&&Number(r.status)!==0){report(r,false,true);}else reportNow(r,e);});
});
on("scanDisks",function(){
 msg("Сканирование подключённых дисков…",true);run("disks",{},function(r,e){
  msg(e?String(e):t("Операция завершена"));if(e){reportNow(null,e);return;}
  r=r||{};state.diskReport=resultText(r);by("diskReport").disabled=false;var list=by("volumes");empty(list);
  each(r.volumes||[],function(v){
   var path=typeof v==="string"?v:v.path,name=typeof v==="string"?fileName(v):v.name||fileName(path);
   if(!path)return;var row=node("div",null,"record"),head=node("div",null,"record-head"),div=node("div");
   div.appendChild(node("h3",name));div.appendChild(node("p",path,"muted"));if(v.efi||v.efiPath)div.appendChild(node("p","EFI найдена: "+(v.efiPath||path+"/EFI"),"muted"));
   div.appendChild(node("p",(v.format||"")+(v.readOnly?" • только чтение":""),"muted"));head.appendChild(div);
   head.appendChild(button(v.efi||v.efiPath?"Выбрать EFI":"Проверить как EFI",function(){run("choose",{kind:"directory",multiple:false,startPath:v.efiPath||path},function(result,error){if(error){msg(String(error));return;}var a=paths(result);if(a.length)setEFI(a[0]);});}));
   row.appendChild(head);list.appendChild(row);
  });
  if(!list.firstChild)list.appendChild(node("p","Смонтированные диски не обнаружены.","muted"));
 });
});
on("diskReport",function(){report(state.diskReport,true,true);});
function matchLocale(input){
 var list=window.AUTOOC_LOCALIZATIONS||{},name=String(input||"").replace(/_/g,"-"),lower=name.toLowerCase(),s=lower.split("-")[0],aliases={iw:"he",in:"id",ji:"yi",no:"nb",tl:"fil",sh:"sr",mo:"ro"};
 if(s==="zh"){return /hant|tw|hk|mo/.test(lower)?"zh-Hant":"zh-Hans";}
 if(list[name])return name;if(list[aliases[s]||s])return aliases[s]||s;return null;
}
function setLocale(selection){
 language=selection;var langs=preferred.length?preferred:[navigator.language||"ru"];
 languageCode=selection==="auto"?(langs.map(matchLocale).filter(function(a){return a;})[0]||"ru"):(matchLocale(selection)||"ru");
 try{localStorage.setItem("autooc.language",selection);}catch(e){}
 document.documentElement.lang=languageCode;
 each(document.querySelectorAll("[data-i18n]"),function(el){el.textContent=t(el.getAttribute("data-i18n"));});
 each(document.querySelectorAll("[data-placeholder]"),function(el){el.placeholder=t(el.getAttribute("data-placeholder"));});
 by("langButton").textContent=t("Язык")+" · "+languageCode;
 if(state.report)report(state.report,state.reportOK,false);
 renderCatalog();renderDevices();
}
function renderLanguages(){
 var list=by("languageOptions"),q=by("languageSearch").value.toLowerCase();empty(list);
 list.appendChild(button("Автоматически",function(){setLocale("auto");show(by("languageOverlay"),false);}));
 var items=window.AUTOOC_LANGUAGES||Object.keys(window.AUTOOC_LOCALIZATIONS||{}).map(function(code){return {code:code,name:code};});
 items.forEach(function(it){var code=it.code||it[0],name=it.name||it.native||it[1]||code,second=it.english||it.en||"";
  if(q&&(code+" "+name+" "+second).toLowerCase().indexOf(q)===-1)return;
  var full=["ru","en","be","uk","pl","de"].indexOf(code)>=0;
  var label=name+" · "+code+(full?"":" ◐")+(selectionMatches(code)?" ✓":"");
  list.appendChild(button(label,function(){setLocale(code);show(by("languageOverlay"),false);}));
 });
}
function selectionMatches(code){return language===code;}
on("langButton",function(){by("languageSearch").value="";renderLanguages();show(by("languageOverlay"),true);by("languageSearch").focus();});
on("closeLanguage",function(){show(by("languageOverlay"),false);});by("languageSearch").addEventListener("input",renderLanguages);
by("globalSearch").addEventListener("input",function(){
 var q=by("globalSearch").value.toLowerCase().replace(/^\s+|\s+$/g,"");if(!q)return;
 var matches=catalogEntries().some(function(e){return (e.name+" "+e.instruction).toLowerCase().indexOf(q)!==-1;});
 if(matches){selectTab("downloads");by("catalogSearch").value=q;renderCatalog();return;}
 each(document.querySelectorAll(".panel"),function(panel){if((panel.getAttribute("data-search")||"").toLowerCase().indexOf(q)!==-1&&active!==panel.id){selectTab(panel.id);}});
});
document.addEventListener("keydown",function(e){if(e.keyCode===27){show(by("languageOverlay"),false);show(by("reportOverlay"),false);}});
try{language=localStorage.getItem("autooc.language")||"auto";}catch(e){language="auto";}
setLocale(language);run("language",{},function(r,e){
 if(!e&&r){preferred=Array.isArray(r.preferred)?r.preferred:(r.preferred?[r.preferred]:[]);by("systemInfo").textContent=(r.systemVersion||"")+" · "+(r.architecture||"");setLocale(language);}
});
})();
