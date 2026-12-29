'use strict';
// Run the compiled renderer with the same project loader as the compatibility suite.
const {spawnSync} = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const renderer = path.join(root, 'assets/js/renderer.js');

if (!process.versions.electron) {
  const original = fs.readFileSync(renderer, 'utf8');
  const marker = '\tBoot.main();';
  assert.equal(original.split(marker).length, 2, 'Expected one renderer entry point');
  const expose = 'globalThis.__ldtk = {classes:$hxClasses,enums:$hxEnums,App:$hxClasses["App"],Editor:$hxClasses["page.Editor"],Project:$hxClasses["data.Project"]};\n';
  try {
    fs.writeFileSync(renderer, original.replace(marker, expose + marker));
    const child = spawnSync(require('electron'), ['--no-sandbox', __filename], {cwd:root, stdio:'inherit'});
    if (child.error) throw child.error;
    process.exitCode = child.status ?? 1;
  } finally {
    fs.writeFileSync(renderer, original);
  }
  return;
}

const {app, nativeImage, Menu} = require('electron');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'smartive-palettes-'));
const report = path.join(root, 'test-results/palettes');
fs.mkdirSync(report, {recursive:true});
app.setPath('userData', tmp);
app.setAppPath(root);
process.env.LDTK_SMARTIVE_CONTROL_DIR = path.join(tmp, 'control');
app.commandLine.appendSwitch('no-sandbox');
if (process.platform === 'linux') {
  app.commandLine.appendSwitch('use-gl','angle');
  app.commandLine.appendSwitch('use-angle','swiftshader');
}
let started = false;
const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
const timeout = setTimeout(()=>{console.error('Palette tests timed out'); app.exit(1);}, 180000);
app.on('browser-window-created', (_, win) => win.webContents.on('did-finish-load', () => {
  if (started || !win.webContents.getURL().endsWith('/assets/app.html')) return;
  started = true;
  test(win).then(()=>{ clearTimeout(timeout); app.exit(0); }).catch(async error=>{
    console.error(error.stack || error);
    try { fs.writeFileSync(path.join(report,'failure.png'), (await win.webContents.capturePage()).toPNG()); } catch {}
    app.exit(1);
  });
}));

async function test(win) {
  const wc = win.webContents;
  const ev = code => wc.executeJavaScript(code, true);
  const run = (fn,...args) => ev('('+fn.toString()+')(...'+JSON.stringify(args)+')');
  const waitFor = async code => {
    for (let i=0; i<300; ++i) {
      if (await ev(code)) return;
      await delay(50);
    }
    throw Error('Timed out waiting for '+code);
  };
  // Auto-layer cache rebuilds span several editor frames and temporarily own the mouse.
  const ready = () => waitFor('!document.querySelector(".window.progress") && !projectCompatibilityFixture.editor().isPaused()');
  await waitFor('!!(globalThis.__ldtk && __ldtk.App.ME && document.querySelector("#page.home"))');
  win.setSize(1440,960);
  win.show(); win.focus(); wc.focus(); wc.setBackgroundThrottling(false);
  Menu.setApplicationMenu(null);
  await delay(600);
  await ev(fs.readFileSync(path.join(__dirname,'project-compatibility-fixture.js'),'utf8'));
  const png = nativeImage.createFromBitmap(Buffer.alloc(1024*1024*4, 255), {width:1024,height:1024});
  fs.writeFileSync(path.join(tmp,'Castle.png'),png.toPNG());
  const ids = await run(file=>{
    const f = projectCompatibilityFixture, {classes:C,enums:E}=__ldtk, type=E['ldtk.LayerType'];
    f.create(file,false,false);
    const p=f.editor().project, defs=p.defs;
    const entity=defs.layers.find(ld=>ld.type===type.Entities);
    const terrain=defs.layers.find(ld=>ld.type===type.IntGrid);
    const td=defs.createTilesetDef();
    td.tileGridSize=8;
    td.importAtlasImage('Castle.png');
    td.set_identifier('Castle');
    if (!td.isAtlasLoaded()) throw Error('Missing fixture image');
    const tiles=defs.createLayerDef(type.Tiles,'Stone');
    tiles.gridSize=8; tiles.tilesetDefUid=td.uid;
    // createLayerDef prepends layers. Put IntGrids on both sides of the tiles.
    const mask=defs.createLayerDef(type.IntGrid,'Mask');
    mask.addIntGridValue(0x5b7999,'Solid');
    const auto=defs.createLayerDef(type.AutoLayer,'Outline');
    auto.gridSize=terrain.gridSize; auto.autoSourceLayerDefUid=terrain.uid; auto.tilesetDefUid=td.uid;
    const extra=defs.createLayerDef(type.Entities,'Effects');
    // Batch the entities and tidy once, just as loading a project does.
    for(let i=0;i<500;i++) {
      const ed=new C['data.def.EntityDef'](p,p.generateUniqueId_int());
      ed.set_identifier(i===499?'SentryCrawler':'Object_'+i);
      defs.entities.push(ed);
    }
    p.tidy();
    f.install(p);
    const e=f.editor();
    e.selectLayerInstance(e.get_curLevel().getLayerInstance(entity.uid),false);
    return {entity:entity.uid,extra:extra.uid,tiles:tiles.uid,auto:auto.uid,td:td.uid,
      terrain:terrain.uid,mask:mask.uid,
      crawler:defs.entities[defs.entities.length-1].uid,order:defs.layers.map(ld=>ld.uid)};
  },path.join(tmp,'Palette.ldtk'));
  await waitFor('document.querySelectorAll(".palette.entities li.entity").length===501');
  await ready();
  const groups = () => run(()=>Array.from(document.querySelectorAll('#layers .layerGroup'),g=>
    [g.dataset.group,Number(g.querySelector('.count').textContent),g.querySelector('button').getAttribute('aria-expanded')]));
  const click = selector => run(s=>{document.querySelector(s).click();}, selector);
  const walls = '#layers .layerGroup[data-group="Walls"] button';
  const wallOrder=()=>run(()=>Array.from(document.querySelectorAll('#layers .layer[data-group="Walls"]'),l=>Number(l.getAttribute('uid'))));
  const expected=[ids.auto,ids.mask,ids.tiles,ids.terrain];
  assert.deepEqual(ids.order.filter(i=>i!==ids.entity && i!==ids.extra),expected);
  assert.deepEqual(await groups(),[['Entities',2,'true'],['Walls',4,'true']]);
  assert.deepEqual(await wallOrder(),expected);
  await click('#layers .layer[uid="'+ids.mask+'"]');
  assert.equal(await ev('projectCompatibilityFixture.editor().curLayerDefUid'),ids.mask);
  assert.deepEqual(await wallOrder(),expected);
  await click(walls);
  assert.equal(await ev('$("#layers .layer:visible").length'),2);
  assert.deepEqual(await ev('projectCompatibilityFixture.editor().project.defs.layers.map(l=>l.uid)'),ids.order);
  const added=await run(()=>{
    const e=projectCompatibilityFixture.editor();
    const ld=e.project.defs.createLayerDef(__ldtk.enums['ldtk.LayerType'].Tiles,'Temporary');
    e.ge.emit(__ldtk.enums.GlobalEvent.LayerDefAdded);
    return ld.uid;
  });
  await ready();
  assert.deepEqual((await groups())[1],['Walls',5,'false']);
  assert.deepEqual(await wallOrder(),[added,...expected]);
  await run(uid=>{
    const e=projectCompatibilityFixture.editor(),defs=e.project.defs;
    defs.removeLayerDef(defs.layers.find(ld=>ld.uid===uid));
    e.ge.emit(__ldtk.enums.GlobalEvent.LayerDefRemoved(uid));
  },added);
  await ready();
  assert.deepEqual((await groups())[1],['Walls',4,'false']);
  assert.deepEqual(await wallOrder(),expected);
  await click('#layers .layer[uid="'+ids.extra+'"]');
  assert.equal(await ev('projectCompatibilityFixture.editor().curLayerDefUid'),ids.extra);
  console.log('PASS interleaved AutoLayer, IntGrid, Tiles, IntGrid order, collapse, selection, add/remove');

  const query = text => run(q=>{
    const input=document.querySelector('#mainPaletteWrapper input.quickSearch');
    input.value=q;
    input.dispatchEvent(new Event('input',{bubbles:true}));
  },text);
  for(const [text,n] of [['SENTRYcrawler',1],['TrYcr',1],['srycw',0],['',501]]) {
    await query(text);
    assert.equal(await ev('$(".palette.entities li.entity:visible").length'),n,text);
  }
  await query('Crawler');
  await ev('$(".palette.entities li.entity.searchMatched").first().mousedown(); true');
  assert.equal(await ev('projectCompatibilityFixture.editor().get_curTool().getSelectedValue()'),ids.crawler);
  await click('.palette.entities .quickSearch .clear');
  assert.equal(await ev('$(".palette.entities li.entity:visible").length'),501);
  console.log('PASS 501 entities, substring, case, no hits, selection and clear');

  const size=()=>run(()=>{
    const rect=s=>document.querySelector(s).getBoundingClientRect();
    return {w:rect('#mainPanel').width,h:rect('#layers').height,canvas:rect('#webgl').left,
      palette:rect('#mainPaletteWrapper').height,screen:innerWidth};
  });
  const drag=async(selector,dx,dy)=>{
    await ready();
    const from=await run(s=>{
      const edge=document.querySelector(s),r=edge.getBoundingClientRect();
      const x=Math.round(r.left+r.width/2),y=Math.round(r.top+r.height/2);
      const hit=document.elementFromPoint(x,y);
      if (hit!==edge) throw Error(s+' is covered by '+hit?.outerHTML.slice(0,200));
      return {x,y};
    },selector);
    const to={x:from.x+dx,y:from.y+dy};
    win.focus(); wc.focus();
    wc.sendInputEvent({type:'mouseMove',...from});
    await delay(100);
    wc.sendInputEvent({type:'mouseDown',...from,button:'left',clickCount:1});
    const dragging='document.querySelector('+JSON.stringify(selector)+').classList.contains("dragging")';
    await waitFor(dragging);
    wc.sendInputEvent({type:'mouseMove',...to,modifiers:['leftButtonDown']});
    await delay(150);
    wc.sendInputEvent({type:'mouseUp',...to,button:'left',clickCount:1});
    await waitFor('!'+dragging);
    console.log('Drag',selector,from,to,await size());
  };
  await drag('.panelEdge.resizeWidth',230,0);
  await drag('.panelEdge.resizeHeight',0,200);
  const large=await size();
  assert(large.w>480 && large.h>250 && large.w===large.canvas, JSON.stringify(large));
  win.setSize(900,650);
  await waitFor('innerWidth<1300 && document.querySelector("#mainPanel").offsetWidth<=innerWidth/2');
  const small=await size();
  assert(small.w<=small.screen/2 && small.palette>0 && small.canvas===small.w,JSON.stringify(small));
  win.setSize(1440,960);
  await waitFor('document.querySelector("#mainPanel").offsetWidth==='+large.w);
  assert.equal((await size()).w,large.w);
  assert.equal((await size()).h,large.h);
  // Read settings from disk and recreate the page without touching the map file.
  await run(()=>{
    const f=projectCompatibilityFixture,p=f.editor().project;
    __ldtk.App.ME.settings=new __ldtk.classes.Settings();
    f.install(p);
  });
  await ready();
  assert.deepEqual((await groups())[1],['Walls',4,'false']);
  assert.deepEqual(await wallOrder(),expected);
  assert.equal((await size()).w,large.w);
  assert.equal((await size()).h,large.h);
  console.log('PASS native edge drags, viewport constraints and restored settings',large,small);

  await click(walls);
  await run(uid=>{
    const td=projectCompatibilityFixture.editor().project.defs.tilesets.find(t=>t.uid===uid);
    td.setTileCustomData(16383,'CrystalDoor');
    td.setTileCustomData(16382,'SteelDoor');
    td.setTag(272,'Battery',true);
  },ids.td);
  await click('#layers .layer[uid="'+ids.tiles+'"]');
  await waitFor('!!document.querySelector("#mainPaletteWrapper .searchableTiles input.quickSearch")');
  await query('CaStLe');
  assert.equal(await ev('$(".tileSearchResults [role=status]").text()'),'16384 / 16384 tiles');
  assert(await ev('$(".tileHit").length>0 && $(".tileHit").length<64'));
  await query('unknown');
  assert.equal(await ev('$(".tileHit").length'),0);
  await query('baTTeRy');
  assert.equal(await ev('$(".tileHit").attr("data-tile-id")'),'272');
  await query('DOOR');
  assert.equal(await ev('$(".tileHit").length'),2);
  await click('.tileHit[data-tile-id="16383"]');
  assert.deepEqual(await ev('projectCompatibilityFixture.editor().get_curTool().getSelectedValue().ids'),[16383]);
  assert.equal(await ev('$(".palette .tileset:visible").length'),1);
  await query('#16382');
  assert.equal(await ev('$(".tileHit").attr("data-tile-id")'),'16382');
  await query('');
  assert.equal(await ev('$(".tileSearchResults:visible").length'),0);
  assert.deepEqual(await ev('projectCompatibilityFixture.editor().get_curTool().getSelectedValue().ids'),[16383]);
  console.log('PASS 16384 tiles, bounded preview count, tags, names, IDs, selection and clear');
  fs.writeFileSync(path.join(report,'passed.json'),JSON.stringify({large,small,entities:501,tiles:16384},null,2));
}
require(path.join(root,'assets/main.js'));
