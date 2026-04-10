
const el = (id) => document.getElementById(id);

const els = {
  toast: el('toast'),
  tiredEffect: el('tiredEffect'),
  staminaWrap: el('staminaWrap'),
  stFill: el('stFill'),
  stPct: el('stPct'),

  death: el('death'),
  hospitals: el('hospitals'),
  hospitalList: el('hospitalList'),
  deathTitle: el('deathTitle'),
  deathSubtitle: el('deathSubtitle'),
  closeHospitals: el('closeHospitals'),

  menu: el('menu'),
  title: el('title'),
  closeMenu: el('closeMenu'),
  refresh: el('refresh'),
  tabs: el('tabs'),
  sectionTitle: el('sectionTitle'),
  pillHint: el('pillHint'),
  content: el('content'),
};

// The menu panel is the draggable card itself.
els.menuCard = els.menu;
els.menuTop = document.querySelector('.tpDragHandle');

// -----------------------------------------------------------------------------
// Window position / draggable UI (stored client-side)
// -----------------------------------------------------------------------------
const UI_STORE_KEY = 'tp_adminmenu_window_v1';

function readUiPrefs(){
  try{
    const raw = localStorage.getItem(UI_STORE_KEY);
    if (!raw) return { x: 0, y: 0, scale: 1.08 };
    const v = JSON.parse(raw);
    return {
      x: Number.isFinite(v?.x) ? v.x : 0,
      y: Number.isFinite(v?.y) ? v.y : 0,
      scale: Number.isFinite(v?.scale) ? v.scale : 1.08,
    };
  }catch(_){
    return { x: 0, y: 0, scale: 1.08 };
  }
}

function writeUiPrefs(p){
  try{ localStorage.setItem(UI_STORE_KEY, JSON.stringify(p)); }catch(_){ }
}

function applyUiPrefs(){
  if (!els.menuCard) return;
  const prefs = readUiPrefs();
  els.menuCard.style.setProperty('--tp-x', `${prefs.x}px`);
  els.menuCard.style.setProperty('--tp-y', `${prefs.y}px`);
  els.menuCard.style.setProperty('--tp-scale', `${prefs.scale}`);
}

applyUiPrefs();

(function initDrag(){
  if (!els.menuCard || !els.menuTop) return;

  let dragging = false;
  let startX = 0, startY = 0;
  let baseX = 0, baseY = 0;
  let raf = null;
  let pending = null;

  const clamp = (v, min, max) => Math.max(min, Math.min(max, v));

  const getPrefs = () => readUiPrefs();
  const setPrefs = (p) => writeUiPrefs(p);

  function onMove(e){
    if (!dragging) return;
    const dx = e.clientX - startX;
    const dy = e.clientY - startY;

    // Clamp to viewport so it can't be dragged fully off-screen
    const rect = els.menuCard.getBoundingClientRect();
    const vw = window.innerWidth;
    const vh = window.innerHeight;
    const minX = -18;
    const minY = -18;
    const maxX = Math.max(minX, vw - rect.width - 18);
    const maxY = Math.max(minY, vh - rect.height - 18);

    const nx = clamp(baseX + dx, minX, maxX);
    const ny = clamp(baseY + dy, minY, maxY);

    pending = { x: nx, y: ny };
    if (!raf){
      raf = requestAnimationFrame(() => {
        raf = null;
        if (!pending) return;
        els.menuCard.style.setProperty('--tp-x', `${pending.x}px`);
        els.menuCard.style.setProperty('--tp-y', `${pending.y}px`);
      });
    }
  }

  function stop(){
    if (!dragging) return;
    dragging = false;
    els.menuTop.classList.remove('dragging');
    window.removeEventListener('pointermove', onMove);
    window.removeEventListener('pointerup', stop);
    window.removeEventListener('pointercancel', stop);

    const prefs = getPrefs();
    const x = parseFloat(getComputedStyle(els.menuCard).getPropertyValue('--tp-x')) || prefs.x || 0;
    const y = parseFloat(getComputedStyle(els.menuCard).getPropertyValue('--tp-y')) || prefs.y || 0;
    setPrefs({ ...prefs, x, y });
  }

  els.menuTop.addEventListener('pointerdown', (e) => {
    // Don't start dragging when clicking header buttons
    if (e.button !== 0) return;
    if (e.target && e.target.closest && e.target.closest('.iconBtn')) return;
    // Only allow dragging while menu is open
    if (!document.body.classList.contains('tp-open')) return;

    const prefs = getPrefs();
    dragging = true;
    startX = e.clientX;
    startY = e.clientY;
    baseX = prefs.x || 0;
    baseY = prefs.y || 0;
    els.menuTop.classList.add('dragging');
    try{ els.menuTop.setPointerCapture(e.pointerId); }catch(_){ }
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', stop);
    window.addEventListener('pointercancel', stop);
  });
})();

let STATE = {
  open: false,
  tab: 'player',
  perms: {},
  players: [],
  selectedPlayer: null,
  lists: { vehicles: {flat:[]}, weapons:{flat:[]}, peds:{flat:[]}, teleports:{flat:[]} },
  saved: { vehicles:[], loadouts:[], locations:[], outfits:[], peds:[] },
  config: {},
};

function setOpenClass(isOpen){
  try{
    if (isOpen) document.body.classList.add('tp-open');
    else document.body.classList.remove('tp-open');
  }catch(_){}
}


let currentHospitals = [];
let activeHospitalIndex = 0;

const TABS = [
  { id:'player',    name:'Player',    tag:'Self' },
  { id:'appearance',name:'Appearance',tag:'Outfits' },
  { id:'weapons',   name:'Weapons',   tag:'Loadout' },
  { id:'vehicles',  name:'Vehicles',  tag:'Spawner' },
  { id:'teleport',  name:'Teleport',  tag:'Move' },
  { id:'online',    name:'Online',    tag:'Players' },
  { id:'saved',     name:'Saved',     tag:'Presets' },
  { id:'misc',      name:'Misc',      tag:'Tools' },
];

function show(node){ node.classList.remove('hidden'); }
function hide(node){ node.classList.add('hidden'); }


function requestCloseMenu(){
  // Optimistic close: hide instantly, then notify Lua to release focus/state
  try{
    STATE.open = false;
    setOpenClass(false);
    renderMenu();
  }catch(_){ }
  post('tpam_closeMenu', {});
}

function toast(text){
  if (!els.toast) return;
  els.toast.textContent = text || 'OK';
  show(els.toast);
  setTimeout(()=>hide(els.toast), 1600);
}

function post(name, data){
  fetch(`https://${GetParentResourceName()}/${name}`, {
    method:'POST',
    headers:{'Content-Type':'application/json'},
    body: JSON.stringify(data || {})
  }).catch(()=>{});
}

function can(key){
  return !!(STATE.perms && (STATE.perms.all || STATE.perms[key]));
}

function val(id){
  const e = document.getElementById(id);
  return e ? e.value : '';
}

function card({title, desc, body, inputs, buttons}){
  const wrap = document.createElement('div');
  wrap.className = 'cardAction';

  const t = document.createElement('div');
  t.className = 'cardTitle';
  t.textContent = title || '';

  const d = document.createElement('div');
  d.className = 'cardDesc';
  d.textContent = desc || '';

  wrap.appendChild(t);
  if (desc) wrap.appendChild(d);

  if (body){
    wrap.appendChild(body);
  }

  if (inputs && inputs.length){
    const row = document.createElement('div');
    row.className = 'row';
    inputs.forEach(inp=>{
      if (inp.type === 'select'){
        const s = document.createElement('select');
        s.className = 'select';
        s.id = inp.id;
        (inp.options||[]).forEach(o=>{
          const opt = document.createElement('option');
          opt.value = o.value;
          opt.textContent = o.label;
          s.appendChild(opt);
        });
        row.appendChild(s);
      } else if (inp.type === 'range') {
        const wrapR = document.createElement('div');
        wrapR.className = 'rangeWrap';

        const i = document.createElement('input');
        i.className = 'range';
        i.type = 'range';
        i.id = inp.id;
        i.min = (inp.min ?? 0);
        i.max = (inp.max ?? 100);
        i.step = (inp.step ?? 1);
        i.value = (inp.value ?? 0);

        const valSpan = document.createElement('div');
        valSpan.className = 'rangeVal';
        valSpan.textContent = String(i.value);
        i.addEventListener('input', ()=>{ valSpan.textContent = String(i.value); });

        wrapR.appendChild(i);
        wrapR.appendChild(valSpan);
        row.appendChild(wrapR);
      } else {
        const i = document.createElement('input');
        i.className = 'input';
        i.id = inp.id;
        i.placeholder = inp.placeholder || '';
        i.value = inp.value || '';
        row.appendChild(i);
      }
    });
    wrap.appendChild(row);
  }

  if (buttons && buttons.length){
    const actions = document.createElement('div');
    actions.className = 'actions';
    buttons.forEach(b=>{
      const btn = document.createElement('button');
      btn.className = 'btn';
      if (b.kind === 'danger') btn.classList.add('danger');
      if (b.kind === 'ghost') btn.classList.add('ghost');
      btn.textContent = b.label || 'OK';
      btn.disabled = !!b.disabled;
      btn.onclick = ()=>b.onClick && b.onClick();
      actions.appendChild(btn);
    });
    wrap.appendChild(actions);
  }

  return wrap;
}

function renderTabs(){
  els.tabs.innerHTML = '';

  // If perms haven't arrived yet, show all tabs to avoid a blank UI.
  const hasPerms = STATE.perms && Object.keys(STATE.perms).length > 0;

  const visibleTabs = hasPerms
    ? TABS.filter(t => can(`tab_${t.id}`))
    : TABS.slice();

  (visibleTabs.length ? visibleTabs : TABS.slice(0,1)).forEach(t=>{
    const div = document.createElement('div');
    div.className = 'tab' + (STATE.tab === t.id ? ' active' : '');
    div.onclick = ()=>{ STATE.tab = t.id; renderMenu(); };
    div.innerHTML = `<span>${t.name}</span><span class="tag">${t.tag}</span>`;
    els.tabs.appendChild(div);
  });
}


function playerSelectBody(){
  const wrap = document.createElement('div');
  wrap.className = 'row';

  const sel = document.createElement('select');
  sel.className = 'select';
  sel.id = 'playerSelect';

  const none = document.createElement('option');
  none.value = '';
  none.textContent = 'Select a player…';
  sel.appendChild(none);

  (STATE.players||[]).forEach(p=>{
    const opt = document.createElement('option');
    opt.value = String(p.id);
    opt.textContent = `[${p.id}] ${p.name}`;
    sel.appendChild(opt);
  });

  if (STATE.selectedPlayer !== null) sel.value = String(STATE.selectedPlayer);

  sel.onchange = ()=>{
    const v = sel.value;
    STATE.selectedPlayer = v ? Number(v) : null;
    renderMenu();
  };

  wrap.appendChild(sel);
  return wrap;
}

function listSelectBody({searchId, selectId, items, placeholder}){
  const wrap = document.createElement('div');
  wrap.className = 'col';

  const row = document.createElement('div');
  row.className = 'row';

  const s = document.createElement('input');
  s.className = 'input';
  s.id = searchId;
  s.placeholder = placeholder || 'Search…';

  const sel = document.createElement('select');
  sel.className = 'select';
  sel.id = selectId;

  row.appendChild(s);
  row.appendChild(sel);
  wrap.appendChild(row);

  function refill(){
    const q = (s.value || '').toLowerCase();
    sel.innerHTML = '';
    const filtered = (items||[]).filter(it=>{
      const a = (it.name || it.label || '').toLowerCase();
      const b = (it.model || it.spawn || it.weapon || '').toLowerCase();
      return !q || a.includes(q) || b.includes(q);
    }).slice(0, 200);

    filtered.forEach(it=>{
      const opt = document.createElement('option');
      opt.value = it.model || it.spawn || it.weapon || it.value || it.name || '';
      opt.textContent = it.name ? `${it.name} (${opt.value})` : (it.label || opt.value);
      sel.appendChild(opt);
    });
  }

  s.oninput = refill;
  refill();
  return wrap;
}
function pickerBody({idPrefix, categories, items, valueKey, labelKey, subKey, placeholder}){
  // categories: [{ name, items }]
  // items: flat array if categories missing; will be grouped by item.category
  const wrap = document.createElement('div');

  // Build categories if missing
  let cats = Array.isArray(categories) && categories.length ? categories : null;
  if (!cats){
    const by = {};
    (items||[]).forEach(it=>{
      const c = (it && it.category) ? String(it.category) : 'All';
      by[c] = by[c] || [];
      by[c].push(it);
    });
    cats = Object.keys(by).sort((a,b)=>a.localeCompare(b)).map(name=>({name, items: by[name]}));
  }

  const selectedId = `${idPrefix}Pick`;
  const hidden = document.createElement('input');
  hidden.type = 'hidden';
  hidden.id = selectedId;
  hidden.value = '';

  const picker = document.createElement('div');
  picker.className = 'picker';

  const colCats = document.createElement('div');
  colCats.className = 'pickerCol';
  const hdrCats = document.createElement('div');
  hdrCats.className = 'pickerHdr';
  hdrCats.textContent = 'Categories';
  colCats.appendChild(hdrCats);

  const listCats = document.createElement('div');
  listCats.className = 'pickerList';
  colCats.appendChild(listCats);

  const colItems = document.createElement('div');
  colItems.className = 'pickerCol';
  const hdrItems = document.createElement('div');
  hdrItems.className = 'pickerHdr';
  hdrItems.textContent = 'Items';
  colItems.appendChild(hdrItems);

  const searchWrap = document.createElement('div');
  searchWrap.className = 'pickerSearch';
  const search = document.createElement('input');
  search.className = 'input';
  search.placeholder = placeholder || 'Search…';
  searchWrap.appendChild(search);
  colItems.appendChild(searchWrap);

  const listItems = document.createElement('div');
  listItems.className = 'pickerList';
  colItems.appendChild(listItems);

  const footer = document.createElement('div');
  footer.className = 'pickerFooter';
  footer.id = `${idPrefix}Selected`;
  footer.textContent = 'Selected: none';
  colItems.appendChild(footer);

  picker.appendChild(colCats);
  picker.appendChild(colItems);

  let activeCat = 0;

  function setSelected(it){
    if (!it) return;
    const valKey = valueKey || 'model';
    const labelK = labelKey || 'name';
    const val = it[valKey] ?? it.value ?? it.model ?? it.weapon ?? it.name ?? '';
    hidden.value = String(val);
    const label = it[labelK] ?? it.label ?? it.name ?? String(val);
    footer.textContent = `Selected: ${label}`;
  }

  function renderItems(){
    listItems.innerHTML = '';
    const q = (search.value||'').toLowerCase();
    const base = (cats[activeCat] && Array.isArray(cats[activeCat].items)) ? cats[activeCat].items : [];
    const filtered = q ? base.filter(it=>{
      const label = (it[labelKey||'name'] ?? it.label ?? it.name ?? '').toString().toLowerCase();
      const sub = (subKey ? (it[subKey] ?? '') : (it[valueKey||'model'] ?? it.model ?? it.weapon ?? '')).toString().toLowerCase();
      return label.includes(q) || sub.includes(q);
    }) : base;

    filtered.forEach((it)=>{
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'pickerBtn';
      const label = (it[labelKey||'name'] ?? it.label ?? it.name ?? '').toString();
      btn.textContent = label || '(unnamed)';

      const subVal = subKey ? (it[subKey] ?? '') : (it[valueKey||'model'] ?? it.model ?? it.weapon ?? '');
      if (subVal){
        const sub = document.createElement('span');
        sub.className = 'sub';
        sub.textContent = String(subVal);
        btn.appendChild(sub);
      }

      btn.onclick = ()=>{
        // active styling
        [...listItems.querySelectorAll('.pickerBtn')].forEach(b=>b.classList.remove('active'));
        btn.classList.add('active');
        setSelected(it);
      };
      listItems.appendChild(btn);
    });

    if (filtered.length === 0){
      const empty = document.createElement('div');
      empty.className = 'muted';
      empty.style.padding = '10px 12px';
      empty.textContent = 'No results.';
      listItems.appendChild(empty);
    }
  }

  function renderCats(){
    listCats.innerHTML = '';
    cats.forEach((c, idx)=>{
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'pickerBtn' + (idx === activeCat ? ' active' : '');
      btn.textContent = c.name || `Category ${idx+1}`;
      const sub = document.createElement('span');
      sub.className = 'sub';
      sub.textContent = `${(c.items||[]).length} item(s)`;
      btn.appendChild(sub);
      btn.onclick = ()=>{
        activeCat = idx;
        [...listCats.querySelectorAll('.pickerBtn')].forEach(b=>b.classList.remove('active'));
        btn.classList.add('active');
        // clear selection when switching categories
        hidden.value = '';
        footer.textContent = 'Selected: none';
        renderItems();
      };
      listCats.appendChild(btn);
    });
  }

  search.oninput = renderItems;

  renderCats();
  renderItems();

  wrap.appendChild(picker);
  wrap.appendChild(hidden);
  return wrap;
}


function renderTab(){
  els.content.innerHTML = '';

  if (STATE.tab === 'player'){
    els.sectionTitle.textContent = 'Player';
    els.pillHint.textContent = 'Self options';

    els.content.appendChild(card({
      title:'Health',
      desc:'Heal/armor/revive yourself instantly.',
      buttons:[
        {label:'Heal', onClick:()=>post('tpam_action',{action:'heal'}), disabled:!can('heal')},
        {label:'Armor', onClick:()=>post('tpam_action',{action:'armor'}), disabled:!can('armor')},
        {label:'Revive', onClick:()=>post('tpam_action',{action:'reviveSelf'}), disabled:!can('reviveSelf')},
      ]
    }));

    els.content.appendChild(card({
      title:'Movement',
      desc:'God/invisible/super jump/no ragdoll.',
      buttons:[
        {label:'Godmode', onClick:()=>post('tpam_action',{action:'toggleGod'}), disabled:!can('god')},
        {label:'Invisible', onClick:()=>post('tpam_action',{action:'toggleInvisible'}), disabled:!can('invisible')},
        {label:'No Ragdoll', onClick:()=>post('tpam_action',{action:'toggleNoRagdoll'}), disabled:!can('noragdoll')},
        {label:'Super Jump', onClick:()=>post('tpam_action',{action:'toggleSuperJump'}), disabled:!can('superjump')},
      ]
    }));

    els.content.appendChild(card({
      title:'NoClip',
      desc:'Toggle noclip. Default keybind F2.',
      buttons:[
        {label:'Toggle', onClick:()=>post('tpam_action',{action:'noclip'}), disabled:!can('noclip')},
      ]
    }));

    els.content.appendChild(card({
      title:'Utilities',
      desc:'Quick tools.',
      buttons:[
        {label:'Copy Coords', onClick:()=>post('tpam_action',{action:'copyCoords'}), disabled:!can('coords')},
        {label:'Delete Gun', onClick:()=>post('tpam_action',{action:'toggleDeleteGun'}), disabled:!can('deleteGun')},
      ]
    }));

    return;
  }

  if (STATE.tab === 'appearance'){
    els.sectionTitle.textContent = 'Appearance';
    els.pillHint.textContent = 'Peds / outfits';

    const peds = (STATE.lists && STATE.lists.peds && STATE.lists.peds.flat) ? STATE.lists.peds.flat : [];

    els.content.appendChild(card({
      title:'Set Ped (Self)',
      desc:'Change your player model.',
      body: pickerBody({idPrefix:'ped', categories:(STATE.lists&&STATE.lists.peds&&STATE.lists.peds.categories)?STATE.lists.peds.categories:null, items:peds, valueKey:'model', labelKey:'name', subKey:'model', placeholder:'Scroll or search…'}),
      buttons:[
        {label:'Apply', onClick:()=>post('tpam_action',{action:'setPed', model:val('pedPick')}), disabled:!can('setPed')},
      ]
    }));

    els.content.appendChild(card({
      title:'Clothing (Basic)',
      desc:'Set component/prop variations. Component: 0-11, Prop: 0-7.',
      inputs:[
        {id:'compId', placeholder:'Component ID (0-11)'},
        {id:'compDrawable', placeholder:'Drawable'},
        {id:'compTexture', placeholder:'Texture'},
      ],
      buttons:[
        {label:'Set Component', onClick:()=>post('tpam_action',{action:'setComponent', cid:val('compId'), drawable:val('compDrawable'), tex:val('compTexture')}), disabled:!can('appearance')},
      ]
    }));

    els.content.appendChild(card({
      title:'Props (Basic)',
      desc:'Prop ID: 0-7 (hat=0, glasses=1, ears=2, watch=6, bracelet=7).',
      inputs:[
        {id:'propId', placeholder:'Prop ID (0-7)'},
        {id:'propDrawable', placeholder:'Drawable (-1 clears)'},
        {id:'propTexture', placeholder:'Texture'},
      ],
      buttons:[
        {label:'Set Prop', onClick:()=>post('tpam_action',{action:'setProp', pid:val('propId'), drawable:val('propDrawable'), tex:val('propTexture')}), disabled:!can('appearance')},
      ]
    }));

    els.content.appendChild(card({
      title:'Outfits',
      desc:'Save/apply your full outfit (model + components + props).',
      inputs:[
        {id:'outfitName', placeholder:'Outfit name'},
        {type:'select', id:'outfitSel', options:(STATE.saved.outfits||[]).map(o=>({value:o.name,label:o.name}))},
      ],
      buttons:[
        {label:'Save', onClick:()=>post('tpam_saved_outfit',{action:'save', name:val('outfitName')}), disabled:!can('outfits')},
        {label:'Apply', onClick:()=>post('tpam_saved_apply_outfit',{name:val('outfitSel')}), disabled:!can('outfits')},
        {label:'Delete', onClick:()=>post('tpam_saved_outfit',{action:'delete', name:val('outfitSel')}), disabled:!can('outfits')},
      ]
    }));

    return;
  }

  if (STATE.tab === 'weapons'){
    els.sectionTitle.textContent = 'Weapons';
    els.pillHint.textContent = 'Give / remove';

    const weapons = (STATE.lists && STATE.lists.weapons && STATE.lists.weapons.flat) ? STATE.lists.weapons.flat : [];

    els.content.appendChild(card({
      title:'Give Weapon',
      desc:'Give yourself a weapon from the list (or paste spawn name).',
      body: pickerBody({idPrefix:'wp', categories:(STATE.lists && STATE.lists.weapons && STATE.lists.weapons.categories)?STATE.lists.weapons.categories:null, items:weapons, valueKey:'name', labelKey:'label', placeholder:'Browse or search…'}),
      inputs:[
        {id:'wpAmmo', placeholder:'Ammo (default 250)', value:'250'}
      ],
      buttons:[
        {label:'Give', onClick:()=>post('tpam_action',{action:'giveWeapon', weapon:val('wpPick'), ammo:val('wpAmmo')}), disabled:!can('giveWeapon')},
      ]
    }));

    els.content.appendChild(card({
      title:'Ammo & Removal',
      desc:'Refill ammo for all weapons, or remove everything.',
      buttons:[
        {label:'Refill Ammo', onClick:()=>post('tpam_action',{action:'refillAmmo'}), disabled:!can('refillAmmo')},
        {label:'Remove All', onClick:()=>post('tpam_action',{action:'removeWeapons'}), disabled:!can('removeWeapons'), kind:'danger'},
      ]
    }));

    return;
  }

  if (STATE.tab === 'vehicles'){
    els.sectionTitle.textContent = 'Vehicles';
    els.pillHint.textContent = 'Spawner / options';

    const vehicles = (STATE.lists && STATE.lists.vehicles && STATE.lists.vehicles.flat) ? STATE.lists.vehicles.flat : [];

    els.content.appendChild(card({
      title:'Vehicle Spawner',
      desc:'Spawn from imported lists or paste model name.',
      body: pickerBody({idPrefix:'veh', categories:(STATE.lists&&STATE.lists.vehicles&&STATE.lists.vehicles.categories)?STATE.lists.vehicles.categories:null, items:vehicles, valueKey:'model', labelKey:'name', subKey:'model', placeholder:'Browse categories or search…'}),
      inputs:[
        {id:'vehModel', placeholder:'Or type a vehicle model…'},
      ],
      buttons:[
        {label:'Spawn', onClick:()=>{
          const model = val('vehModel') || val('vehPick');
          post('tpam_action',{action:'spawnVehicle', model});
        }, disabled:!can('spawnVehicle')},
      ]
    }));

    els.content.appendChild(card({
      title:'Vehicle Options',
      desc:'Operate on your current vehicle.',
      inputs:[
        {id:'plate', placeholder:'Plate text (8 chars max)'},
      ],
      buttons:[
        {label:'Repair', onClick:()=>post('tpam_action',{action:'repairVehicle'}), disabled:!can('repairVehicle')},
        {label:'Flip', onClick:()=>post('tpam_action',{action:'flipVehicle'}), disabled:!can('flipVehicle')},
        {label:'Delete', onClick:()=>post('tpam_action',{action:'deleteVehicle'}), disabled:!can('deleteVehicle'), kind:'danger'},
        {label:'Set Plate', onClick:()=>post('tpam_action',{action:'setPlate', plate:val('plate')}), disabled:!can('setPlate')},
      ]
    }));

    els.content.appendChild(card({
      title:'Vehicle Mods (Quick)',
      desc:'Fast tuning tools (optimized).',
      inputs:[
        {id:'primaryColor', placeholder:'Primary color id (0-160)'},
        {id:'secondaryColor', placeholder:'Secondary color id (0-160)'},
        {id:'livery', placeholder:'Livery id'},
        {id:'extraId', placeholder:'Extra id (0-20)'},
      ],
      buttons:[
        {label:'Max Upgrades', onClick:()=>post('tpam_action',{action:'maxUpgrades'}), disabled:!can('vehicleMods')},
        {label:'Set Colors', onClick:()=>post('tpam_action',{action:'setColors', p:val('primaryColor'), s:val('secondaryColor')}), disabled:!can('vehicleMods')},
        {label:'Set Livery', onClick:()=>post('tpam_action',{action:'setLivery', livery:val('livery')}), disabled:!can('vehicleMods')},
        {label:'Toggle Extra', onClick:()=>post('tpam_action',{action:'toggleExtra', extra:val('extraId')}), disabled:!can('vehicleMods')},
      ]
    }));

    els.content.appendChild(card({
      title:'Personal Vehicle',
      desc:'Doors/hood/trunk/windows/engine.',
      buttons:[
        {label:'Engine', onClick:()=>post('tpam_action',{action:'toggleEngine'}), disabled:!can('personalVehicle')},
        {label:'Doors', onClick:()=>post('tpam_action',{action:'toggleDoors'}), disabled:!can('personalVehicle')},
        {label:'Hood', onClick:()=>post('tpam_action',{action:'toggleHood'}), disabled:!can('personalVehicle')},
        {label:'Trunk', onClick:()=>post('tpam_action',{action:'toggleTrunk'}), disabled:!can('personalVehicle')},
        {label:'Windows', onClick:()=>post('tpam_action',{action:'toggleWindows'}), disabled:!can('personalVehicle')},
      ]
    }));

    return;
  }

  if (STATE.tab === 'teleport'){
    els.sectionTitle.textContent = 'Teleport';
    els.pillHint.textContent = 'Locations';

    const tele = (STATE.lists && STATE.lists.teleports && STATE.lists.teleports.flat) ? STATE.lists.teleports.flat : [];

    els.content.appendChild(card({
      title:'Teleport Locations',
      desc:'Teleport to configured locations (imported from legacy or configured).',
      body: listSelectBody({searchId:'tpSearch', selectId:'tpSelect', items:tele, placeholder:'Search location…'}),
      buttons:[
        {label:'Teleport', onClick:()=>post('tpam_action',{action:'teleportTo', name:val('tpSelect')}), disabled:!can('teleportList')},
        {label:'To Waypoint', onClick:()=>post('tpam_action',{action:'tpToWp'}), disabled:!can('tpToWp')},
      ]
    }));

    els.content.appendChild(card({
      title:'Saved Locations',
      desc:'Permanent saved locations (Saved tab) or quick session save/go.',
      buttons:[
        {label:'Save Session Loc', onClick:()=>post('tpam_action',{action:'saveLoc'}), disabled:!can('saveLoc')},
        {label:'Go Session Loc', onClick:()=>post('tpam_action',{action:'goLoc'}), disabled:!can('goLoc')},
      ]
    }));

    return;
  }

  if (STATE.tab === 'online'){
    els.sectionTitle.textContent = 'Online Players';
    els.pillHint.textContent = 'Moderation';

    els.content.appendChild(card({
      title:'Select Player',
      desc:'Pick a player to manage.',
      body: playerSelectBody(),
      buttons:[
        {label:'Refresh', onClick:()=>post('tpam_action',{action:'refreshPlayers'}), disabled:!can('onlineMenu')},
      ]
    }));

    const t = STATE.selectedPlayer;
    els.content.appendChild(card({
      title:'Actions',
      desc:'Teleport, summon, spectate, heal/revive, kick/ban.',
      inputs:[
        {id:'banReason', placeholder:'Ban reason (optional)'},
        {id:'banMinutes', placeholder:'Temp ban minutes (blank=perm)'},
      ],
      buttons:[
        {label:'TP To', onClick:()=>post('tpam_action',{action:'tpToPlayer', target:t}), disabled:!t || !can('tpToPlayer')},
        {label:'Bring', onClick:()=>post('tpam_action',{action:'bringPlayer', target:t}), disabled:!t || !can('bringPlayer')},
        {label:'Spectate', onClick:()=>post('tpam_action',{action:'spectate', target:t}), disabled:!t || !can('spectate')},
        {label:'Heal', onClick:()=>post('tpam_action',{action:'healPlayer', target:t}), disabled:!t || !can('healPlayer')},
        {label:'Revive', onClick:()=>post('tpam_action',{action:'revivePlayer', target:t}), disabled:!t || !can('revivePlayer')},
        {label:'Kick', onClick:()=>post('tpam_action',{action:'kick', target:t}), disabled:!t || !can('kick'), kind:'danger'},
        {label:'Ban', onClick:()=>post('tpam_action',{action:'ban', target:t, reason:val('banReason'), minutes:val('banMinutes')}), disabled:!t || !can('ban'), kind:'danger'},
      ]
    }));

    return;
  }

  if (STATE.tab === 'saved'){
    els.sectionTitle.textContent = 'Saved';
    els.pillHint.textContent = 'Presets';

    
    els.content.appendChild(card({
      title:'Imported Presets (Client Saves)',
      desc:'If a player has legacy saves on their PC, they are auto-imported and appear as [legacy] presets below. Use Reload Lists if they just used legacy or changed presets.',
      rows:[
        {k:'Scanned', v:String((STATE.saved?.outfits||[]).filter(x=>String(x.name||'').startsWith('[legacy]')).length
                          + (STATE.saved?.vehicles||[]).filter(x=>String(x.name||'').startsWith('[legacy]')).length
                          + (STATE.saved?.loadouts||[]).filter(x=>String(x.name||'').startsWith('[legacy]')).length
                          + (STATE.saved?.locations||[]).filter(x=>String(x.name||'').startsWith('[legacy]')).length)},
      ],
      buttons:[
        {label:'Reload Lists', onClick:()=>post('tpam_action',{action:'reloadLists'}), disabled:!can('openMenu'), kind:'ghost'},
      ]
    }));

els.content.appendChild(card({
      title:'Saved Vehicles',
      desc:'Save and respawn tuned vehicles (mods/colors/extras).',
      inputs:[
        {id:'svVehName', placeholder:'Preset name'},
        {type:'select', id:'svVehSel', options:(STATE.saved.vehicles||[]).map(v=>({value:v.name,label:v.name}))},
      ],
      buttons:[
        {label:'Save Current', onClick:()=>post('tpam_saved_vehicle',{action:'save', name:val('svVehName')}), disabled:!can('saved')},
        {label:'Spawn Preset', onClick:()=>post('tpam_saved_apply_vehicle',{name:val('svVehSel')}), disabled:!can('spawnVehicle')},
        {label:'Delete', onClick:()=>post('tpam_saved_vehicle',{action:'delete', name:val('svVehSel')}), disabled:!can('saved'), kind:'danger'},
      ]
    }));

    els.content.appendChild(card({
      title:'Saved Loadouts',
      desc:'Save current weapons + ammo.',
      inputs:[
        {id:'svLoName', placeholder:'Loadout name'},
        {type:'select', id:'svLoSel', options:(STATE.saved.loadouts||[]).map(v=>({value:v.name,label:v.name}))},
      ],
      buttons:[
        {label:'Save', onClick:()=>post('tpam_saved_loadout',{action:'save', name:val('svLoName')}), disabled:!can('saved')},
        {label:'Apply', onClick:()=>post('tpam_saved_apply_loadout',{name:val('svLoSel')}), disabled:!can('giveWeapon')},
        {label:'Delete', onClick:()=>post('tpam_saved_loadout',{action:'delete', name:val('svLoSel')}), disabled:!can('saved'), kind:'danger'},
      ]
    }));

    els.content.appendChild(card({
      title:'Saved Locations',
      desc:'Permanent teleport points.',
      inputs:[
        {id:'svLocName', placeholder:'Location name'},
        {type:'select', id:'svLocSel', options:(STATE.saved.locations||[]).map(v=>({value:v.name,label:v.name}))},
      ],
      buttons:[
        {label:'Save Here', onClick:()=>post('tpam_saved_location',{action:'save', name:val('svLocName')}), disabled:!can('saved')},
        {label:'Teleport', onClick:()=>post('tpam_saved_tp_location',{name:val('svLocSel')}), disabled:!can('teleportList')},
        {label:'Delete', onClick:()=>post('tpam_saved_location',{action:'delete', name:val('svLocSel')}), disabled:!can('saved'), kind:'danger'},
      ]
    }));

    els.content.appendChild(card({
      title:'Refresh',
      desc:'Reload saved data from server.',
      buttons:[
        {label:'Refresh', onClick:()=>post('tpam_action',{action:'refreshState'}), disabled:!can('openMenu')}
      ]
    }));

    return;
  }

  if (STATE.tab === 'misc'){
    els.sectionTitle.textContent = 'Misc';
    els.pillHint.textContent = 'World / entity';

    els.content.appendChild(card({
      title:'Vision',
      desc:'Night vision / thermal.',
      buttons:[
        {label:'Night Vision', onClick:()=>post('tpam_action',{action:'toggleNightVision'}), disabled:!can('nightvision')},
        {label:'Thermal', onClick:()=>post('tpam_action',{action:'toggleThermal'}), disabled:!can('thermal')},
      ]
    }));

    els.content.appendChild(card({
      title:'Player Markers',
      desc:'Overhead names and player blips.',
      buttons:[
        {label:'Overhead Names', onClick:()=>post('tpam_action',{action:'toggleOverhead'}), disabled:!can('overhead')},
        {label:'Player Blips', onClick:()=>post('tpam_action',{action:'toggleBlips'}), disabled:!can('playerblips')},
      ]
    }));

    els.content.appendChild(card({
      title:'Entity Spawner',
      desc:'Spawn an object by model name.',
      inputs:[
        {id:'objModel', placeholder:'Object model name'},
      ],
      buttons:[
        {label:'Spawn', onClick:()=>post('tpam_action',{action:'spawnObject', model:val('objModel')}), disabled:!can('spawnEntity')},
        {label:'Delete Aimed', onClick:()=>post('tpam_action',{action:'deleteAimed'}), disabled:!can('deleteEntity'), kind:'danger'},
      ]
    }));

    

// ==========================
// Character Creator (Freemode)
// ==========================
const parentOpts = [];
for (let i=0;i<=45;i++){ parentOpts.push({label:`${i}`, value:String(i)}); }

els.content.appendChild(card({
  title:'Character Creator (Freemode)',
  desc:'Switch to MP Freemode (male/female) and edit genetics + face. Applies to your current ped.',
  inputs:[
    {label:'Gender', id:'ccGender', type:'select', options:[{label:'Male', value:'male'},{label:'Female', value:'female'}]},
    {label:'Mother', id:'ccMother', type:'select', options:parentOpts},
    {label:'Father', id:'ccFather', type:'select', options:parentOpts},
    {label:'Resemblance (ShapeMix)', id:'ccShape', type:'range', min:0, max:1, step:0.01, value:0.5},
    {label:'Skin Tone (SkinMix)', id:'ccSkin', type:'range', min:0, max:1, step:0.01, value:0.5},
  ],
  buttons:[
    {label:'Apply Genetics', onClick:()=>post('tpam_action',{action:'creator_applyParents', gender:val('ccGender'), mother:val('ccMother'), father:val('ccFather'), shape:val('ccShape'), skin:val('ccSkin')}), disabled:!can('appearance')},
  ]
}));

const featureOpts = [
  {label:'Nose Width', value:'0'},
  {label:'Nose Peak Height', value:'1'},
  {label:'Nose Peak Length', value:'2'},
  {label:'Nose Bone Height', value:'3'},
  {label:'Nose Peak Lowering', value:'4'},
  {label:'Nose Bone Twist', value:'5'},
  {label:'Eyebrow Height', value:'6'},
  {label:'Eyebrow Depth', value:'7'},
  {label:'Cheekbone Height', value:'8'},
  {label:'Cheekbone Width', value:'9'},
  {label:'Cheek Width', value:'10'},
  {label:'Eyes', value:'11'},
  {label:'Lips', value:'12'},
  {label:'Jaw Width', value:'13'},
  {label:'Jaw Height', value:'14'},
  {label:'Chin Length', value:'15'},
  {label:'Chin Position', value:'16'},
  {label:'Chin Width', value:'17'},
  {label:'Chin Shape', value:'18'},
  {label:'Neck Width', value:'19'},
];

els.content.appendChild(card({
  title:'Face Feature',
  desc:'Pick a feature and adjust (-1.0 to 1.0).',
  inputs:[
    {label:'Feature', id:'ccFeatId', type:'select', options:featureOpts},
    {label:'Value', id:'ccFeatVal', type:'range', min:-1, max:1, step:0.01, value:0.0},
  ],
  buttons:[
    {label:'Apply Feature', onClick:()=>post('tpam_action',{action:'creator_setFeature', id:val('ccFeatId'), value:val('ccFeatVal')}), disabled:!can('appearance')},
  ]
}));

els.content.appendChild(card({
  title:'Hair & Eyes',
  desc:'Basic hair + eye controls (freemode).',
  inputs:[
    {label:'Hair Style (Drawable)', id:'ccHair', placeholder:'0', value:'0'},
    {label:'Hair Color', id:'ccHairCol', placeholder:'0-63', value:'0'},
    {label:'Hair Highlight', id:'ccHairHi', placeholder:'0-63', value:'0'},
    {label:'Eye Color', id:'ccEye', placeholder:'0-31', value:'0'},
  ],
  buttons:[
    {label:'Apply Hair', onClick:()=>post('tpam_action',{action:'creator_setHair', style:val('ccHair'), col:val('ccHairCol'), hi:val('ccHairHi')}), disabled:!can('appearance')},
    {label:'Apply Eyes', onClick:()=>post('tpam_action',{action:'creator_setEyes', eye:val('ccEye')}), disabled:!can('appearance')},
  ]
}));

els.content.appendChild(card({
      title:'World',
      desc:'Clear area around you.',
      buttons:[
        {label:'Clear Area', onClick:()=>post('tpam_action',{action:'clearArea'}), disabled:!can('clearArea')},
      ]
    }));

    return;
  }
}

function renderMenu(){
  if (!STATE.open){
    hide(els.menu);
    return;
  }
  show(els.menu);
  if (els.title) els.title.textContent = (STATE.config && STATE.config.UI && STATE.config.UI.Title) ? STATE.config.UI.Title : 'TwoPoint Admin Menu';
  renderTabs();
  renderTab();
}

function renderHospitals(){
  els.hospitalList.innerHTML = '';
  currentHospitals.forEach((h,i)=>{
    const div = document.createElement('div');
    div.className = 'item' + (i===activeHospitalIndex ? ' active' : '');
    div.textContent = h.label || `Hospital ${i+1}`;
    div.onclick = ()=>{ activeHospitalIndex=i; renderHospitals(); };
    els.hospitalList.appendChild(div);
  });
}

window.addEventListener('message', (event)=>{
  const data = event.data || {};

  if (data.action === 'toast') return toast(data.text);

  if (data.action === 'clipboard'){
    const txt = data.text || '';
    if (navigator.clipboard && txt){ navigator.clipboard.writeText(txt).catch(()=>{}); }
    return;
  }

  if (data.action === 'openMenu'){
    STATE.open = true;
  setOpenClass(true);
    STATE.perms = data.perms || {};
    STATE.players = data.players || [];
    STATE.selectedPlayer = null;
    STATE.config = data.config || {};
    // state lists/saved may come via separate 'state' message
    
    // header (server name + player name)
    if (data.header){
      const sEl = document.getElementById('serverName');
      const pEl = document.getElementById('playerName');
      if (sEl) sEl.textContent = data.header.server || 'Server';
      if (pEl) pEl.textContent = data.header.player || 'Player';
    }
renderMenu();
    return;
  }

  if (data.action === 'closeMenu'){
    STATE.open = false;
  setOpenClass(false);
    renderMenu();
    return;
  }

  if (data.action === 'updatePlayers'){
    STATE.players = data.players || [];
    renderMenu();
    return;
  }

  if (data.action === 'state'){
    // merge server state
    const s = data.state || {};
    if (s.perms) STATE.perms = s.perms;
    if (s.lists) STATE.lists = Object.assign({}, STATE.lists || {}, s.lists);
    if (s.saved) STATE.saved = Object.assign({}, STATE.saved || {}, s.saved);
    renderMenu();
    return;
  }

  if (data.action === 'stamina'){
    if (data.show){
      show(els.staminaWrap);
      const pct = Math.max(0, Math.min(100, Number(data.pct || 0)));
      els.stFill.style.width = pct + '%';
      els.stPct.textContent = pct.toFixed(0) + '%';
    } else {
      hide(els.staminaWrap);
    }
    return;
  }

  if (data.action === 'effect'){
    if (data.show) els.tiredEffect.classList.remove('hidden');
    else els.tiredEffect.classList.add('hidden');
    return;
  }

  if (data.action === 'deathUI'){
    currentHospitals = data.hospitals || [];
    activeHospitalIndex = 0;
    els.deathTitle.textContent = data.title || "You died";
    els.deathSubtitle.textContent = data.subtitle || "Press E to revive here or R to revive at hospital";
    show(els.death);
    hide(els.hospitals);
    return;
  }

  if (data.action === 'showHospitals'){
    currentHospitals = data.hospitals || currentHospitals;
    show(els.hospitals);
    renderHospitals();
    return;
  }

  if (data.action === 'hideDeathUI'){
    hide(els.death); hide(els.hospitals);
    return;
  }
});

document.addEventListener('keydown', (e)=>{
  if (els.hospitals && !els.hospitals.classList.contains('hidden')){
    if (e.key === 'Enter'){
      e.preventDefault();
      post('tpam_selectHospital', { index: activeHospitalIndex });
    } else if (e.key === 'ArrowDown'){
      e.preventDefault();
      activeHospitalIndex = Math.min(currentHospitals.length-1, activeHospitalIndex+1);
      renderHospitals();
    } else if (e.key === 'ArrowUp'){
      e.preventDefault();
      activeHospitalIndex = Math.max(0, activeHospitalIndex-1);
      renderHospitals();
    } else if (e.key==='Escape' || e.key==='Backspace'){
      e.preventDefault();
      post('tpam_closeHospitals', {});
    }
    return;
  }

  if (STATE.open && (e.key==='Escape' || e.key==='Backspace')){
    e.preventDefault();
    requestCloseMenu();
  }
});

els.closeMenu.addEventListener('click', ()=>requestCloseMenu());
els.refresh.addEventListener('click', ()=>post('tpam_action', { action:'refreshPlayers' }));
els.closeHospitals.addEventListener('click', ()=>post('tpam_closeHospitals', {}));


setOpenClass(STATE.open);