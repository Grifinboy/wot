"""Схема глав (.story) для веб-панели: чтение, проверка, запись и страница редактора.

Файлы глав лежат в репозитории проекта: lua/server/stories/<id>.story (JSON).
Точки глав — lua/server/chapters/points/<id>.points, сцены — lua/server/scenes/<id>.scene
(их ставят в игре, здесь они только читаются для выпадающих списков).
"""
import json
import re
from pathlib import Path

ID_RE = re.compile(r"^[A-Za-z0-9_\-]{1,64}$")
MAX_STORY_BYTES = 512 * 1024

WHEN_TYPES = {"start", "area", "home", "wave_cleared", "health", "counter"}
DO_TYPES = {"say", "wave", "spawn", "scene", "credit", "count", "move", "cast", "despawn",
            "kill", "floor", "retreat", "stage", "finish"}


class StoryError(Exception):
    pass


def stories_dir(repo):
    return Path(repo) / "lua/server/stories"


def _path(repo, story_id):
    if not isinstance(story_id, str) or not ID_RE.match(story_id):
        raise StoryError("Недопустимое имя главы (латиница, цифры, _ и -)")
    return stories_dir(repo) / (story_id + ".story")


def list_stories(repo):
    d = stories_dir(repo)
    out = []
    for p in sorted(d.glob("*.story")) if d.is_dir() else []:
        item = {"id": p.stem}
        try:
            data = json.loads(p.read_text("utf-8"))
            item.update(title=data.get("title", ""), team=data.get("team", ""))
        except (OSError, ValueError):
            item["error"] = "файл не читается"
        out.append(item)
    return out


def load_story(repo, story_id):
    p = _path(repo, story_id)
    if not p.is_file():
        raise StoryError("Нет главы " + story_id)
    try:
        return json.loads(p.read_text("utf-8"))
    except ValueError as exc:
        raise StoryError("Файл главы повреждён: " + str(exc))


def _lua_names(path, pattern):
    try:
        text = Path(path).read_text("utf-8")
    except OSError:
        return []
    return sorted(set(re.findall(pattern, text)))


def refs(repo, data):
    """Что можно выбрать в списках: точки (поставленные в игре), метки сцен, сцены."""
    repo = Path(repo)
    sid = data.get("id", "")
    placed = _lua_names(repo / "lua/server/chapters/points" / (sid + ".points"), r'\["([\w\-]+)"\]\s*=')
    scenes = sorted(p.stem for p in (repo / "lua/server/scenes").glob("*.scene"))
    tags = set()
    for scene in [data.get("scene")] + list(data.get("extraScenes") or []):
        if scene:
            tags.update(_lua_names(repo / "lua/server/scenes" / (scene + ".scene"), r'tag\s*=\s*"([^"]+)"'))
    return {"placed": placed, "scenes": scenes, "sceneTags": sorted(tags)}


def validate(data):
    """Ошибки и предупреждения схемы. Ошибки мешают сохранению, предупреждения — нет."""
    errors, warnings = [], []
    if not isinstance(data, dict):
        return ["Глава должна быть объектом JSON"], []
    if not isinstance(data.get("id"), str) or not ID_RE.match(data["id"]):
        errors.append("Нет корректного id главы")
    stages = data.get("stages")
    if not isinstance(stages, list) or not stages:
        errors.append("Нужен хотя бы один этап")
        return errors, warnings
    ids = [s.get("id") for s in stages if isinstance(s, dict)]
    if len(ids) != len(stages) or not all(isinstance(i, str) and i for i in ids):
        errors.append("У каждого этапа должен быть id")
    if len(set(ids)) != len(ids):
        errors.append("Повторяются id этапов")
    points = {p.get("name") for p in data.get("points") or [] if isinstance(p, dict)}
    enemies = set((data.get("enemies") or {}).keys())
    for s in stages:
        if not isinstance(s, dict):
            continue
        waves, cleared = set(), []
        for n, rule in enumerate(s.get("rules") or [], 1):
            where = "этап «%s», правило %d" % (s.get("id"), n)
            if not isinstance(rule, dict):
                errors.append(where + ": не объект")
                continue
            w = rule.get("when") or {}
            if w.get("type") not in WHEN_TYPES:
                errors.append(where + ": неизвестное «когда» " + str(w.get("type")))
            if w.get("type") == "area" and w.get("point") not in points:
                warnings.append(where + ": точки «%s» нет в списке точек" % w.get("point"))
            if w.get("type") == "wave_cleared":
                cleared.append((where, w.get("wave")))
            for a in rule.get("do") or []:
                t = a.get("type") if isinstance(a, dict) else None
                if t not in DO_TYPES:
                    errors.append(where + ": неизвестное действие " + str(t))
                    continue
                if t == "stage" and a.get("id") not in ids:
                    errors.append(where + ": переход в несуществующий этап «%s»" % a.get("id"))
                if t == "wave":
                    waves.add(a.get("name"))
                    for u in a.get("units") or []:
                        if u.get("enemy") not in enemies and not str(u.get("enemy", "")).isdigit():
                            warnings.append(where + ": враг «%s» не описан в enemies" % u.get("enemy"))
                    if a.get("from") and a.get("from") not in points:
                        warnings.append(where + ": точки «%s» нет в списке точек" % a.get("from"))
                if t in ("spawn", "move", "retreat") and a.get("point") and a.get("point") not in points:
                    warnings.append(where + ": точки «%s» нет в списке точек" % a.get("point"))
        for where, wave in cleared:
            if wave not in waves:
                warnings.append(where + ": волна «%s» не запускается в этом этапе" % wave)
    return errors, warnings


def save_story(repo, story_id, data):
    p = _path(repo, story_id)
    if data.get("id") != story_id:
        raise StoryError("id в данных не совпадает с именем файла")
    errors, warnings = validate(data)
    if errors:
        raise StoryError("Не сохранено:\n" + "\n".join(errors))
    text = json.dumps(data, ensure_ascii=False, indent=2) + "\n"
    if len(text.encode("utf-8")) > MAX_STORY_BYTES:
        raise StoryError("Глава слишком большая")
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".story.tmp")
    tmp.write_text(text, "utf-8")
    tmp.replace(p)
    return warnings


def new_story(repo, story_id, title, team, map_id):
    p = _path(repo, story_id)
    if p.exists():
        raise StoryError("Глава %s уже есть" % story_id)
    data = {
        "id": story_id, "title": title or story_id, "level": 1, "team": team if team in ("horde", "alliance") else "horde",
        "map": int(map_id or 269), "scene": story_id, "extraScenes": [], "quest": 0,
        "reward": {"level": 0, "knowledge": 0}, "allies": {}, "npcs": [], "guard": [],
        "points": [], "stagePoint": {}, "enemies": {},
        "stages": [{"id": "start", "title": "Начало", "rules": [{"when": {"type": "start"}, "do": []}]}],
    }
    save_story(repo, story_id, data)
    return data


STORY_HTML = r"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Chronicles — сюжет</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#14171c;color:#e4e7eb;font:14px system-ui,sans-serif}
header{display:flex;gap:10px;align-items:center;flex-wrap:wrap;padding:12px 16px;border-bottom:1px solid #303845;background:#1a1e25;position:sticky;top:0;z-index:5}
header h1{font-size:18px;margin:0 10px 0 0}a{color:#9bbcff}
button,input,select,textarea{font:inherit;border:1px solid #46515f;border-radius:5px;padding:6px 10px;background:#262d36;color:#e4e7eb}
button{cursor:pointer}button:hover{background:#374351}.primary{border-color:#4f7dd6;color:#cfe0ff}.danger{color:#ffaaaa}
#wrap{display:flex;height:calc(100vh - var(--head,58px))}#board{flex:1;min-width:0;overflow:auto;position:relative;scrollbar-gutter:stable}
#sizer{position:relative}#canvas{position:absolute;left:0;top:0;transform-origin:0 0}
#lanes{display:flex;gap:28px;padding:20px;position:relative;align-items:flex-start;width:max-content}
svg#wires{position:absolute;left:0;top:0;pointer-events:none;overflow:visible}
.zoom{display:inline-flex;gap:4px;align-items:center}.zoom button{padding:4px 9px}#zval{min-width:46px;text-align:center;color:#9da7b6;font-size:13px}
.zoom button.on{border-color:#4f7dd6;color:#cfe0ff}#wrap.noside #side{display:none}
.lane{width:300px;flex:none;background:#181c22;border:1px solid #303845;border-radius:10px;padding:10px}
.lane h2{font-size:15px;margin:2px 4px 10px;display:flex;justify-content:space-between;gap:6px}
.lane h2 small{color:#9da7b6;font-weight:normal}.lane.start-lane{border-color:#4f7dd6}
.card{background:#222831;border:1px solid #3a4452;border-radius:8px;margin-bottom:10px;cursor:pointer}
.card:hover{border-color:#6a7b92}.card.sel{border-color:#e9bf78;box-shadow:0 0 0 1px #e9bf78}
.when{padding:7px 10px;border-bottom:1px solid #3a4452;background:#2a3240;border-radius:8px 8px 0 0;font-weight:600;color:#b9d0ff}
.acts{padding:6px 10px}.act{padding:2px 0;color:#d7dde5;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.act .d{color:#e9bf78;font-size:12px;margin-right:4px}.act.say{color:#cfe7c9}.act.flow{color:#ffcf8a}
.addrule{width:100%;border-style:dashed;color:#9da7b6}
#side{width:clamp(280px,28vw,390px);flex:none;border-left:1px solid #303845;background:#1a1e25;overflow:auto;padding:14px}
#side h3{margin:4px 0 10px;font-size:15px}.row{display:flex;gap:6px;align-items:center;margin:6px 0;flex-wrap:wrap}
.row label{min-width:70px;color:#9da7b6}.row input,.row select{flex:1;min-width:80px}.row textarea{flex:1;min-height:54px}
.actbox{border:1px solid #3a4452;border-radius:7px;padding:8px;margin:8px 0;background:#20262e}
.actbox .top{display:flex;gap:6px}.actbox .top select{flex:1}
.mini{padding:3px 8px;font-size:12px}.msg{white-space:pre-wrap;margin:8px 0;color:#c4d7f5}.err{color:#ffabab}.warn{color:#e9bf78}
textarea.json{width:100%;min-height:320px;font:12px monospace;background:#101318}
.muted{color:#9da7b6}.legend{font-size:12px;color:#9da7b6}
@media(max-width:800px){#wrap{flex-direction:column;height:auto}#side{width:auto;border-left:0;border-top:1px solid #303845}#board{height:65vh}header h1{display:none}}
</style></head><body>
<header><h1>Сюжет</h1>
<select id="pick"></select><button id="newbtn">+ Глава</button>
<button id="addstage">+ Этап</button><button id="headbtn">Шапка главы</button>
<button id="save" class="primary">Сохранить и reload ale</button>
<span class="zoom" title="Масштаб: колесо мыши (к курсору), Ctrl+0 — по ширине. Shift+колесо — прокрутка, схему можно тащить мышью"><button id="zout">−</button><span id="zval">100%</span><button id="zin">+</button><button id="zfit">По ширине</button><button id="z100">1:1</button></span>
<button id="sidebtn" title="Скрыть или показать правую панель">Панель ▸</button>
<span id="status" class="muted"></span><span style="flex:1"></span><a href="/">← Сервер</a></header>
<div id="wrap"><div id="board"><div id="sizer"><div id="canvas"><div id="lanes"></div><svg id="wires"></svg></div></div></div>
<aside id="side"><p class="muted">Выбери правило на схеме или добавь новое.</p>
<p class="legend">Стрелки: <span style="color:#ffcf8a">оранжевая</span> — переход в этап, <span style="color:#8fd3ff">голубая</span> — волна → «волна перебита», <span style="color:#c7a6ff">сиреневая</span> — счётчик.</p></aside></div>
<script>
const $=id=>document.getElementById(id);
const WHEN={start:"Этап начался",area:"Игрок вошёл в точку",home:"Союзник дошёл до места",wave_cleared:"Волна перебита",health:"Здоровье NPC ниже",counter:"Счётчик дошёл до"};
const WHEN_F={start:[],area:[["point","point","Точка"]],home:[["who","who","Кто"],["timeout","num","Ждать не больше, сек"]],wave_cleared:[["wave","wave","Волна"]],health:[["who","who","Кто"],["pct","num","%"]],counter:[["counter","counter","Счётчик"],["n","num","Сколько"]]};
const DO={say:"Реплика",wave:"Волна врагов",spawn:"Создать NPC",scene:"Показать сцену",credit:"Засчитать цель",count:"+1 к счётчику",move:"NPC идёт",cast:"NPC кастует",despawn:"Убрать NPC",kill:"Убить NPC",floor:"Не ниже % здоровья",retreat:"Отступает",stage:"Перейти в этап",finish:"Конец главы"};
const DO_F={say:[["who","who","Кто"],["text","text","Текст"],["yell","bool","Крик (слышат все)"]],
 wave:[["name","text","Имя волны"],["units","units","Состав"],["from","point","Откуда"],["march","bool","Идёт к лагерю"]],
 spawn:[["entry","num","Entry"],["point","point","Точка"],["tag","text","Метка"]],scene:[["id","scene","Сцена"]],
 credit:[["entry","num","Entry цели"]],count:[["counter","counter","Счётчик"]],move:[["who","who","Кто"],["point","point","Куда"]],
 cast:[["who","who","Кто"],["spell","num","Заклинание"]],despawn:[["who","who","Кто"]],kill:[["who","who","Кто"]],
 floor:[["who","who","Кто"],["pct","num","%"]],retreat:[["who","who","Кто"],["point","point","Куда"],["after","num","Исчезнет через, с"]],
 stage:[["id","stage","Этап"]],finish:[]};
let D=null,refs={},cur=null,sel=null,dirty=false;
function status(t,cls){$("status").textContent=t;$("status").className=cls||"muted";}
async function api(url,body){
  const o=body?{method:"POST",headers:{"Content-Type":"application/json","X-Panel-Request":"1"},body:JSON.stringify(body)}:{};
  const r=await fetch(url,{...o,cache:"no-store"});const d=await r.json();if(!r.ok)throw Error(d.error||"Ошибка");return d;}
function esc(t){return String(t??"").replace(/[&<>"]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));}
function mark(){dirty=true;status("Есть несохранённые изменения","warn");}
// ---- списки для выбора
function points(){const s=new Set((D.points||[]).map(p=>p.name));(refs.placed||[]).forEach(p=>s.add(p));return [...s].sort();}
function waves(){const s=new Set();for(const st of D.stages)for(const r of st.rules||[])for(const a of r.do||[])if(a.type==="wave"&&a.name)s.add(a.name);return [...s];}
function whos(){const s=new Set((D.npcs||[]).map(n=>n.tag));(refs.sceneTags||[]).forEach(t=>s.add(t));waves().forEach(w=>s.add(w));
  for(const st of D.stages)for(const r of st.rules||[])for(const a of r.do||[])if(a.type==="spawn"&&a.tag)s.add(a.tag);return [...s].filter(Boolean).sort();}
function counters(){const s=new Set();for(const st of D.stages)for(const r of st.rules||[]){if(r.when?.type==="counter")s.add(r.when.counter);for(const a of r.do||[])if(a.type==="count")s.add(a.counter);}return [...s].filter(Boolean);}
// ---- текст карточек
function whenText(w){w=w||{};const f={area:" «"+(w.point||"?")+"»",home:" "+(w.who||"?"),wave_cleared:" «"+(w.wave||"?")+"»",health:" "+(w.who||"?")+" ≤ "+(w.pct??"?")+"%",counter:" "+(w.counter||"?")+" = "+(w.n??"?")}[w.type]||"";return (WHEN[w.type]||w.type)+f;}
function actText(a){const u=(a.units||[]).map(x=>(x.count||1)+"× "+((D.enemies||{})[x.enemy]?.name||x.enemy)).join(", ");
  const t={say:(a.who||"?")+": «"+(a.text||"")+"»",wave:(a.name||"")+": "+u+" ← "+(a.from||"?"),spawn:(a.entry||"?")+" у «"+(a.point||"?")+"»"+(a.tag?" ("+a.tag+")":""),
   scene:a.id,credit:a.entry,count:a.counter,move:(a.who||"?")+" → "+(a.point||"?"),cast:(a.who||"?")+" — "+(a.spell||"?"),despawn:a.who,kill:a.who,
   floor:(a.who||"?")+" ≥ "+(a.pct??"?")+"%",retreat:(a.who||"?")+" → "+(a.point||"?"),stage:"→ "+(a.id||"?"),finish:""}[a.type];
  return (DO[a.type]||a.type)+(t!==undefined&&t!==""?": "+t:"");}
// ---- схема
function render(){
  const L=$("lanes");L.innerHTML="";
  D.stages.forEach((st,si)=>{
    const lane=document.createElement("div");lane.className="lane"+((D.start||D.stages[0].id)===st.id?" start-lane":"");lane.id="lane-"+st.id;
    lane.innerHTML="<h2><span>"+esc(st.title||st.id)+" <small>"+esc(st.id)+"</small></span><span><button class='mini' data-act='stage'>✎</button></span></h2>";
    lane.querySelector("[data-act=stage]").onclick=()=>selectStage(si);
    (st.rules||[]).forEach((r,ri)=>{
      const c=document.createElement("div");c.className="card"+(sel&&sel.s===si&&sel.r===ri?" sel":"");c.id="card-"+si+"-"+ri;
      c.innerHTML="<div class='when'>⚑ "+esc(whenText(r.when))+"</div><div class='acts'>"+((r.do||[]).map(a=>"<div class='act "+(a.type==="say"?"say":(a.type==="stage"||a.type==="finish")?"flow":"")+"'>"+(a.delay?"<span class='d'>+"+a.delay+"с</span>":"")+esc(actText(a))+"</div>").join("")||"<div class='act muted'>нет действий</div>")+"</div>";
      c.onclick=()=>selectRule(si,ri);lane.appendChild(c);
    });
    const add=document.createElement("button");add.className="addrule";add.textContent="+ правило";
    add.onclick=()=>{st.rules=st.rules||[];st.rules.push({when:{type:"start"},do:[]});mark();selectRule(si,st.rules.length-1);};
    lane.appendChild(add);L.appendChild(lane);
  });
  requestAnimationFrame(layout);
}
// ---- масштаб: fit = подгонять по ширине окна, иначе ручной zoom
let zoom=1,fit=localStorage.getItem("storyFit")!=="0";
{const z=parseFloat(localStorage.getItem("storyZoom"));if(z>0)zoom=z;}
function layout(){
  const L=$("lanes"),b=$("board"),w=L.offsetWidth,h=L.offsetHeight;
  if(fit)zoom=Math.min(1,Math.max(0.3,(b.clientWidth-2)/w));
  $("canvas").style.transform="scale("+zoom+")";
  $("sizer").style.width=Math.ceil(w*zoom)+"px";$("sizer").style.height=Math.ceil(h*zoom)+"px";
  $("zval").textContent=Math.round(zoom*100)+"%";$("zfit").classList.toggle("on",fit);
  document.documentElement.style.setProperty("--head",document.querySelector("header").offsetHeight+"px");
  wires();
}
function setZoom(z,keepFit,px,py){
  const b=$("board"),old=zoom;if(px===undefined){px=b.clientWidth/2;py=b.clientHeight/2;}
  const cx=b.scrollLeft+px,cy=b.scrollTop+py;
  fit=!!keepFit;if(!fit)zoom=Math.min(2,Math.max(0.3,Math.round(z*100)/100));
  localStorage.setItem("storyFit",fit?"1":"0");localStorage.setItem("storyZoom",zoom);
  if(D)layout();
  b.scrollLeft=cx*zoom/old-px;b.scrollTop=cy*zoom/old-py;
}
$("zin").onclick=()=>setZoom(zoom+0.1);$("zout").onclick=()=>setZoom(zoom-0.1);
$("zfit").onclick=()=>setZoom(zoom,true);$("z100").onclick=()=>setZoom(1);
// колесо мыши — масштаб к курсору; Shift+колесо — прокрутка; схему можно таскать мышью за пустое место
$("board").addEventListener("wheel",e=>{if(e.shiftKey||!e.deltaY)return;e.preventDefault();const r=$("board").getBoundingClientRect();
  setZoom(zoom*(e.deltaY<0?1.1:1/1.1),false,e.clientX-r.left,e.clientY-r.top);},{passive:false});
{let drag=null;const b=$("board");
 b.addEventListener("mousedown",e=>{if(e.button!==0||e.target.closest(".card,button,.lane h2"))return;drag={x:e.clientX,y:e.clientY,l:b.scrollLeft,t:b.scrollTop};b.style.cursor="grabbing";e.preventDefault();});
 addEventListener("mousemove",e=>{if(drag){b.scrollLeft=drag.l-(e.clientX-drag.x);b.scrollTop=drag.t-(e.clientY-drag.y);}});
 addEventListener("mouseup",()=>{if(drag){drag=null;b.style.cursor="";}});}
document.addEventListener("keydown",e=>{if(!(e.ctrlKey||e.metaKey)||/INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName))return;
  if(e.key==="="||e.key==="+"){e.preventDefault();setZoom(zoom+0.1);}else if(e.key==="-"){e.preventDefault();setZoom(zoom-0.1);}else if(e.key==="0"){e.preventDefault();setZoom(zoom,true);}});
$("sidebtn").onclick=()=>{const w=$("wrap");w.classList.toggle("noside");const off=w.classList.contains("noside");
  $("sidebtn").textContent=off?"◂ Панель":"Панель ▸";localStorage.setItem("storySide",off?"0":"1");};
if(localStorage.getItem("storySide")==="0"){$("wrap").classList.add("noside");$("sidebtn").textContent="◂ Панель";}
function openSide(){const w=$("wrap");if(w.classList.contains("noside")){w.classList.remove("noside");$("sidebtn").textContent="Панель ▸";}localStorage.setItem("storySide","1");return $("side");}
new ResizeObserver(()=>D&&layout()).observe($("board"));
function wires(){
  const svg=$("wires"),board=$("lanes"),br=board.getBoundingClientRect();
  svg.setAttribute("width",board.offsetWidth);svg.setAttribute("height",board.offsetHeight);
  let html="<defs>"+["#ffcf8a","#8fd3ff","#c7a6ff"].map((c,i)=>"<marker id='m"+i+"' viewBox='0 0 10 10' refX='9' refY='5' markerWidth='7' markerHeight='7' orient='auto'><path d='M0,0L10,5L0,10z' fill='"+c+"'/></marker>").join("")+"</defs>";
  const box=el=>{const r=el.getBoundingClientRect();return {x:(r.left-br.left)/zoom,y:(r.top-br.top)/zoom,w:r.width/zoom,h:r.height/zoom};};
  const line=(a,b,color,m)=>{const x1=a.x+a.w,y1=a.y+18,x2=b.x,y2=b.y+16;const back=x2<x1;
    const dx=Math.max(40,Math.abs(x2-x1)/2);const p=back?`M${a.x},${y1} C${a.x-60},${y1} ${b.x+b.w+60},${y2} ${b.x+b.w},${y2}`:`M${x1},${y1} C${x1+dx},${y1} ${x2-dx},${y2} ${x2},${y2}`;
    html+=`<path d='${p}' fill='none' stroke='${color}' stroke-width='2' opacity='.85' marker-end='url(#m${m})'/>`;};
  D.stages.forEach((st,si)=>(st.rules||[]).forEach((r,ri)=>{
    const from=$("card-"+si+"-"+ri);if(!from)return;
    for(const a of r.do||[]){
      if(a.type==="stage"){const t=$("lane-"+a.id);if(t)line(box(from),box(t),"#ffcf8a",0);}
      if(a.type==="wave"||a.type==="count")(st.rules||[]).forEach((r2,rj)=>{const w=r2.when||{};
        if((a.type==="wave"&&w.type==="wave_cleared"&&w.wave===a.name)||(a.type==="count"&&w.type==="counter"&&w.counter===a.counter)){
          const t=$("card-"+si+"-"+rj);if(t&&rj!==ri){const A=box(from),B=box(t);
            const c=a.type==="wave"?"#8fd3ff":"#c7a6ff",m=a.type==="wave"?1:2;
            html+=`<path d='M${A.x+A.w},${A.y+A.h/2} C${A.x+A.w+40},${A.y+A.h/2} ${B.x+B.w+40},${B.y+14} ${B.x+B.w},${B.y+14}' fill='none' stroke='${c}' stroke-width='2' opacity='.8' marker-end='url(#m${m})'/>`;}}});
    }
  }));
  svg.innerHTML=html;
}
// ---- поля формы
function opts(list,v,empty){return (empty?"<option value=''>—</option>":"")+list.map(x=>"<option"+(x===v?" selected":"")+">"+esc(x)+"</option>").join("")+(v&&!list.includes(v)?"<option selected>"+esc(v)+"</option>":"");}
function field(obj,[key,kind,label],onchange){
  const row=document.createElement("div");row.className="row";const v=obj[key];
  let html="<label>"+esc(label)+"</label>";
  const dl=(id,list)=>"<datalist id='"+id+"'>"+list.map(x=>"<option value='"+esc(x)+"'>").join("")+"</datalist>";
  const uid="dl"+Math.random().toString(36).slice(2);
  if(kind==="point")html+="<select>"+opts(points(),v,true)+"</select>";
  else if(kind==="stage")html+="<select>"+opts(D.stages.map(s=>s.id),v,true)+"</select>";
  else if(kind==="scene")html+="<select>"+opts(refs.scenes||[],v,true)+"</select>";
  else if(kind==="who"||kind==="wave"||kind==="counter"){const list=kind==="who"?whos():kind==="wave"?waves():counters();html+="<input list='"+uid+"' value='"+esc(v??"")+"'>"+dl(uid,list);}
  else if(kind==="num")html+="<input type='number' step='any' value='"+esc(v??"")+"'>";
  else if(kind==="bool")html+="<input type='checkbox'"+(v?" checked":"")+" style='flex:none'>";
  else if(kind==="text"&&key==="text")html+="<textarea maxlength='255'>"+esc(v??"")+"</textarea>";
  else if(kind==="units"){row.innerHTML="<label>"+esc(label)+"</label>";const box=document.createElement("div");box.style.flex="1";
    (obj.units=obj.units||[]).forEach((u,i)=>{const r=document.createElement("div");r.className="row";
      r.innerHTML="<select>"+opts(Object.keys(D.enemies||{}),u.enemy)+"</select><input type='number' min='1' value='"+(u.count||1)+"' style='max-width:70px'><button class='mini danger'>×</button>";
      const [s,n,x]=r.children;s.onchange=()=>{u.enemy=s.value;onchange();};n.oninput=()=>{u.count=Math.max(1,parseInt(n.value)||1);onchange();};x.onclick=()=>{obj.units.splice(i,1);onchange(true);};box.appendChild(r);});
    const add=document.createElement("button");add.className="mini";add.textContent="+ враг";add.onclick=()=>{obj.units.push({enemy:Object.keys(D.enemies||{})[0]||"",count:1});onchange(true);};
    box.appendChild(add);row.appendChild(box);return row;}
  else html+="<input value='"+esc(v??"")+"'>";
  row.innerHTML=html;const inp=row.querySelector("input,select,textarea");
  const set=()=>{let val=kind==="bool"?inp.checked:kind==="num"?(inp.value===""?undefined:Number(inp.value)):inp.value;
    if(val===undefined||val===""||val===false)delete obj[key];else obj[key]=val;onchange();};
  inp.addEventListener(kind==="bool"||inp.tagName==="SELECT"?"change":"input",set);return row;}
// ---- правая панель
function selectRule(si,ri){sel={s:si,r:ri};const st=D.stages[si],r=st.rules[ri];render();
  const S=openSide();S.innerHTML="<h3>Этап «"+esc(st.title||st.id)+"», правило "+(ri+1)+"</h3>";
  const upd=(full)=>{mark();if(full)selectRule(si,ri);else render();};
  const w=r.when=r.when||{type:"start"};
  const wr=document.createElement("div");wr.className="row";wr.innerHTML="<label>Когда</label><select>"+Object.entries(WHEN).map(([k,t])=>"<option value='"+k+"'"+(k===w.type?" selected":"")+">"+t+"</option>").join("")+"</select>";
  wr.querySelector("select").onchange=e=>{r.when={type:e.target.value};upd(true);};S.appendChild(wr);
  (WHEN_F[w.type]||[]).forEach(f=>S.appendChild(field(w,f,upd)));
  const h=document.createElement("h3");h.textContent="Сделать";h.style.marginTop="14px";S.appendChild(h);
  (r.do=r.do||[]).forEach((a,ai)=>{
    const b=document.createElement("div");b.className="actbox";
    b.innerHTML="<div class='top'><select>"+Object.entries(DO).map(([k,t])=>"<option value='"+k+"'"+(k===a.type?" selected":"")+">"+t+"</option>").join("")+"</select><button class='mini'>↑</button><button class='mini'>↓</button><button class='mini danger'>×</button></div>";
    const [s,up,down,del]=b.querySelector(".top").children;
    s.onchange=()=>{r.do[ai]={type:s.value,delay:a.delay};if(!a.delay)delete r.do[ai].delay;upd(true);};
    up.onclick=()=>{if(ai>0){[r.do[ai-1],r.do[ai]]=[r.do[ai],r.do[ai-1]];upd(true);}};
    down.onclick=()=>{if(ai<r.do.length-1){[r.do[ai+1],r.do[ai]]=[r.do[ai],r.do[ai+1]];upd(true);}};
    del.onclick=()=>{r.do.splice(ai,1);upd(true);};
    b.appendChild(field(a,["delay","num","Пауза, с"],upd));
    (DO_F[a.type]||[]).forEach(f=>b.appendChild(field(a,f,upd)));S.appendChild(b);});
  const row=document.createElement("div");row.className="row";
  row.innerHTML="<button>+ действие</button><span style='flex:1'></span><button class='mini'>↑ правило</button><button class='mini'>↓</button><button class='danger'>Удалить правило</button>";
  const [add,,mu,md,dr]=row.children;
  add.onclick=()=>{r.do.push({type:"say"});upd(true);};
  mu.onclick=()=>{if(ri>0){[st.rules[ri-1],st.rules[ri]]=[st.rules[ri],st.rules[ri-1]];mark();selectRule(si,ri-1);}};
  md.onclick=()=>{if(ri<st.rules.length-1){[st.rules[ri+1],st.rules[ri]]=[st.rules[ri],st.rules[ri+1]];mark();selectRule(si,ri+1);}};
  dr.onclick=()=>{if(confirm("Удалить правило?")){st.rules.splice(ri,1);sel=null;mark();render();$("side").innerHTML="";}};
  S.appendChild(row);}
function selectStage(si){sel=null;const st=D.stages[si];render();const S=openSide();S.innerHTML="<h3>Этап</h3>";
  const upd=()=>{mark();render();};
  const idRow=field(st,["id","text","id"],()=>{});const inp=idRow.querySelector("input");
  inp.onchange=()=>{const old=st.id,nv=inp.value.trim();if(!/^[A-Za-z0-9_]+$/.test(nv)||D.stages.some(s=>s!==st&&s.id===nv)){alert("id: латиница, цифры, _; не повторяться");inp.value=old;return;}
    st.id=nv;for(const s of D.stages)for(const r of s.rules||[])for(const a of r.do||[])if(a.type==="stage"&&a.id===old)a.id=nv;if(D.start===old)D.start=nv;upd();};
  S.appendChild(idRow);S.appendChild(field(st,["title","text","Название"],upd));
  const row=document.createElement("div");row.className="row";
  row.innerHTML="<button>Сделать первым</button><button class='mini'>← левее</button><button class='mini'>правее →</button><button class='danger'>Удалить этап</button>";
  const [first,l,r,del]=row.children;
  first.onclick=()=>{D.start=st.id;upd();};
  l.onclick=()=>{if(si>0){[D.stages[si-1],D.stages[si]]=[D.stages[si],D.stages[si-1]];mark();selectStage(si-1);}};
  r.onclick=()=>{if(si<D.stages.length-1){[D.stages[si+1],D.stages[si]]=[D.stages[si],D.stages[si+1]];mark();selectStage(si+1);}};
  del.onclick=()=>{if(D.stages.length>1&&confirm("Удалить этап «"+st.id+"» со всеми правилами?")){D.stages.splice(si,1);mark();render();$("side").innerHTML="";}};
  S.appendChild(row);}
function headEditor(){sel=null;render();const S=openSide();const head={...D};delete head.stages;
  S.innerHTML="<h3>Шапка главы</h3><p class='muted'>Точки, враги (enemies), союзники, награда, сцены. Этапы правятся на схеме.</p><textarea class='json'></textarea><div class='row'><button class='primary'>Применить</button></div><div class='msg'></div>";
  const ta=S.querySelector("textarea");ta.value=JSON.stringify(head,null,2);
  S.querySelector("button").onclick=()=>{try{const h=JSON.parse(ta.value);if(h.id!==D.id)throw Error("id менять нельзя");D={...h,stages:D.stages};mark();render();S.querySelector(".msg").textContent="Применено. Не забудь сохранить.";}
    catch(e){S.querySelector(".msg").textContent=e.message;S.querySelector(".msg").className="msg err";}};}
// ---- загрузка и сохранение
async function loadList(select){const d=await api("/api/stories");$("pick").innerHTML=d.stories.map(s=>"<option value='"+esc(s.id)+"'>"+esc((s.title||s.id)+" ("+s.id+")")+"</option>").join("");
  if(select)$("pick").value=select;if($("pick").value)await open($("pick").value);}
async function open(id){if(dirty&&!confirm("Есть несохранённые изменения. Открыть другую главу?")){$("pick").value=cur;return;}
  const d=await api("/api/story?id="+encodeURIComponent(id));D=d.story;refs=d.refs;cur=id;dirty=false;sel=null;$("side").innerHTML="";render();
  status(d.warnings.length?("Предупреждений: "+d.warnings.length):"Глава загружена",d.warnings.length?"warn":"muted");if(d.warnings.length)showMsgs([],d.warnings);}
function showMsgs(err,warn){const S=openSide();const m=document.createElement("div");m.className="msg";
  m.innerHTML=err.map(e=>"<div class='err'>✖ "+esc(e)+"</div>").join("")+warn.map(e=>"<div class='warn'>⚠ "+esc(e)+"</div>").join("");S.prepend(m);}
$("pick").onchange=e=>open(e.target.value);
$("save").onclick=async()=>{if(!D)return;try{status("Сохраняю…");const d=await api("/api/story",{id:cur,story:D});dirty=false;
  status(d.message,"muted");if(d.warnings.length)showMsgs([],d.warnings);}catch(e){status("Ошибка","err");$("side").innerHTML="";showMsgs(e.message.split("\n"),[]);}};
$("addstage").onclick=()=>{if(!D)return;let n=D.stages.length+1;while(D.stages.some(s=>s.id==="stage"+n))n++;D.stages.push({id:"stage"+n,title:"Новый этап",rules:[{when:{type:"start"},do:[]}]});mark();selectStage(D.stages.length-1);};
$("headbtn").onclick=()=>D&&headEditor();
$("newbtn").onclick=async()=>{const id=prompt("id новой главы (латиница, например ch2_horde)");if(!id)return;const title=prompt("Название главы")||id;
  const team=confirm("Глава за Орду? (Отмена — за Альянс)")?"horde":"alliance";
  try{await api("/api/story/new",{id,title,team,map:269});await loadList(id);}catch(e){alert(e.message);}};
window.addEventListener("beforeunload",e=>{if(dirty){e.preventDefault();e.returnValue="";}});
loadList().catch(e=>status(e.message,"err"));
</script></body></html>"""
