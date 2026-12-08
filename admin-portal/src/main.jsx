import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import {
  Activity, AlertTriangle, ArrowDownRight, ArrowUpRight, Bell, Check, CheckCheck, Cloud,
  ChevronDown, ChevronLeft, ChevronRight, CircleHelp, Clock3, Command, Gamepad2,
  LayoutDashboard, LogOut, MessageCircle, MessageSquare, MoreHorizontal, Plus,
  Radio, RefreshCw, Search, Send, Settings2, ShieldCheck, Smartphone, Sparkles, Trash2,
  Users, X, Zap,
} from 'lucide-react';
import './styles.css';

const API='/api/v1';
const templates={
  'Maintenance Break':{title:'🛠️ Server Maintenance',message:'Ludo servers will undergo maintenance in 15 minutes. Please finish your current match!'},
  'New Feature':{title:'✨ New Ludo Board Unlocked!',message:'Check out the new Royal Palace board now available in the lobby!'},
};
const categoryIcon={'Maintenance Break':'🔧','New Feature':'✨','Special Event':'🎉','Urgent Alert':'🚨'};
const fmtDate=value=>new Intl.DateTimeFormat('en',{month:'short',day:'numeric',hour:'numeric',minute:'2-digit'}).format(new Date(value));
const fmtMaybeDate=value=>value?fmtDate(value):'Not available';

function App(){
  const [token,setToken]=useState(localStorage.getItem('lwf-admin-token')||'');
  const [username,setUsername]=useState(localStorage.getItem('lwf-admin-user')||'');
  const [page,setPage]=useState('Overview');
  const [online,setOnline]=useState(0);
  const [cloudOverview,setCloudOverview]=useState(null);
  const [onlinePlayers,setOnlinePlayers]=useState([]);
  const [onlinePlayersError,setOnlinePlayersError]=useState('');
  const [selectedOnlinePlayer,setSelectedOnlinePlayer]=useState(null);
  const [announcements,setAnnouncements]=useState([]);
  const [feedback,setFeedback]=useState([]);
  const [toast,setToast]=useState('');
  const [refresh,setRefresh]=useState(0);
  const [selected,setSelected]=useState(null);
  const [filter,setFilter]=useState('All');
  const [search,setSearch]=useState('');
  const [busy,setBusy]=useState(false);
  const [form,setForm]=useState({category:'Maintenance Break',title:templates['Maintenance Break'].title,message:templates['Maintenance Break'].message,ttlSeconds:604800});
  const previousFeedbackRef=useRef(null);
  const notify=msg=>{setToast(msg);setTimeout(()=>setToast(''),3200)};
  const request=async(path,options={})=>{
    const res=await fetch(API+path,{...options,headers:{'Content-Type':'application/json',...(token?{Authorization:`Bearer ${token}`} : {}),...(options.headers||{})}});
    const data=res.status===204?null:await res.json().catch(()=>null);
    if(!res.ok)throw new Error(data?.message||data?.detail||data?.error||`Request failed (${res.status})`);return data;
  };
  const load=async()=>{
    const results=await Promise.allSettled([request('/admin/stats'),request('/admin/announcements'),request('/admin/feedback'),request('/admin/online-players'),request('/admin/cloud/overview')]);
    const [stats,announcementRows,feedbackRows,playerRows,cloudRows]=results;
    const failure=results.find(result=>result.status==='rejected');
    if(failure&&/401|Authentication/.test(failure.reason?.message||'')){setToken('');localStorage.removeItem('lwf-admin-token');return;}
    if(stats.status==='fulfilled')setOnline(Number(stats.value.onlinePlayers)||0);
    if(cloudRows.status==='fulfilled')setCloudOverview(cloudRows.value);
    if(announcementRows.status==='fulfilled')setAnnouncements(announcementRows.value);
    if(feedbackRows.status==='fulfilled'){
      const rows=feedbackRows.value;
      const previous=previousFeedbackRef.current;
      if(previous&&rows.some(row=>row.status==='unread'&&(!previous.has(row.id)||previous.get(row.id)!==row.updatedAt))){
        const sound=new Audio('/admin/audio/new-msg.mp3');sound.volume=0.65;sound.play().catch(()=>{});
      }
      previousFeedbackRef.current=new Map(rows.map(row=>[row.id,row.updatedAt]));
      setFeedback(rows);
    }
    if(playerRows.status==='fulfilled'){
      setOnlinePlayers(playerRows.value);
      setOnlinePlayersError('');
      if(stats.status!=='fulfilled')setOnline(playerRows.value.length);
      setSelectedOnlinePlayer(current=>playerRows.value.find(x=>x.playerId===current?.playerId)||null);
    }else{
      setOnlinePlayersError('Player details are temporarily unavailable. The live count is still shown above.');
      if(stats.status!=='fulfilled')notify(playerRows.reason?.message||stats.reason?.message||'Could not load online players.');
    }
  };
  useEffect(()=>{if(!token)return;load();const id=setInterval(()=>load(),12000);return()=>clearInterval(id)},[token,refresh]);
  const unread=feedback.filter(f=>f.status==='unread').length;
  const activeCount=announcements.filter(a=>a.active&&Date.parse(a.expiresAt)>Date.now()).length;
  const login=async(e)=>{e.preventDefault();setBusy(true);try{const d=await fetch(API+'/admin/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username:e.currentTarget.username.value,password:e.currentTarget.password.value})}).then(async r=>{const x=await r.json();if(!r.ok)throw Error(x.error);return x});setToken(d.token);setUsername(d.username);localStorage.setItem('lwf-admin-token',d.token);localStorage.setItem('lwf-admin-user',d.username)}catch(err){notify(err.message)}finally{setBusy(false)}};
  const logout=()=>{previousFeedbackRef.current=null;localStorage.removeItem('lwf-admin-token');localStorage.removeItem('lwf-admin-user');setToken('');setUsername('')};
  const sendBroadcast=async(e)=>{e.preventDefault();setBusy(true);try{await request('/admin/announcements',{method:'POST',body:JSON.stringify(form)});notify('Announcement published. Players will receive it in their mailbox.');setRefresh(x=>x+1);setPage('Broadcasts')}catch(err){notify(err.message)}finally{setBusy(false)}};
  const updateForm=(key,value)=>setForm(f=>({...f,[key]:value}));
  const applyTemplate=category=>{const t=templates[category];if(t)setForm(f=>({...f,category,...t}));else setForm(f=>({...f,category}))};
  const resend=async a=>{try{await request(`/admin/announcements/${a.id}/resend`,{method:'POST'});notify('A new mailbox announcement was published');setRefresh(x=>x+1)}catch(e){notify(e.message)}};
  const viewAnnouncement=async a=>request(`/admin/announcements/${a.id}`);
  const feedbackFiltered=useMemo(()=>feedback.filter(f=>{
    const match=filter==='All'||(filter==='Unread'?f.status==='unread':filter==='Resolved'?f.status==='resolved':f.category===filter);
    return match&&(!search||`${f.playerName} ${f.playerId} ${f.message}`.toLowerCase().includes(search.toLowerCase()));
  }),[feedback,filter,search]);
  const updateFeedback=async(id,fields)=>{const row=await request(`/admin/feedback/${id}`,{method:'PATCH',body:JSON.stringify(fields)});setFeedback(xs=>xs.map(f=>f.id===id?row:f));setSelected(row);return row};
  const loadFeedbackMessages=useCallback(id=>request(`/admin/feedback/${id}/messages`),[token]);
  const nav=[['Overview',LayoutDashboard],['Online Players',Users],['Broadcasts',Radio],['Feedback',MessageSquare],['Cloud & Cost',Cloud]];
  if(!token)return <Login onSubmit={login} busy={busy} toast={toast}/>;
  return <div className="app-shell">
    <aside className="sidebar">
      <div className="brand"><div className="brand-mark"><Gamepad2 size={20}/></div><div><b>LUDO WORLD</b><span>COMMAND CENTER</span></div></div>
      <div className="workspace"><div className="workspace-icon">LW</div><div className="workspace-label"><b>Ludo World Free</b><span>Production environment</span></div><ChevronDown size={15}/></div>
      <div className="nav-caption">WORKSPACE</div>
      <nav>{nav.map(([label,Icon])=><button key={label} onClick={()=>setPage(label)} className={`nav-item ${page===label?'selected':''}`}><Icon size={18}/><span>{label}</span>{label==='Feedback'&&unread>0&&<em>{unread}</em>}</button>)}</nav>
      <div className="nav-caption second-cap">MANAGE</div>
      <button className="nav-item" onClick={()=>notify('Settings are managed through environment variables')}><Settings2 size={18}/><span>Settings</span></button>
      <div className="sidebar-bottom"><div className="help-card"><div className="help-icon"><CircleHelp size={17}/></div><b>Need a hand?</b><p>Visit the integration guide for client setup.</p><button onClick={()=>window.open('/CLIENT_INTEGRATION.md','_blank')}>View documentation <ArrowUpRight size={13}/></button></div><div className="user-row"><div className="avatar admin-avatar">{username.slice(0,1).toUpperCase()}</div><div className="user-details"><b>{username}</b><span>Administrator</span></div><button title="Sign out" onClick={logout} className="icon-button"><LogOut size={16}/></button></div></div>
    </aside>
    <main className="main-area">
      <header className="topbar"><div className="crumb"><span>Workspace</span><ChevronRight size={14}/><b>{page}</b></div><div className="top-actions"><div className="live-pill"><span className="live-dot"/><b>{online.toLocaleString()}</b> players online</div><div className="healthy-pill"><span className="live-dot"/> Operational</div><button className="top-icon" onClick={()=>setPage('Feedback')}><Bell size={17}/>{unread>0&&<i/>}</button><div className="top-divider"/><div className="avatar admin-avatar">{username.slice(0,1).toUpperCase()}</div><span className="admin-name">{username}</span><ChevronDown size={14}/></div></header>
      <div className="page-wrap">
        {page==='Overview'&&<Overview online={online} unread={unread} announcements={announcements} feedback={feedback} setPage={setPage} />}
        {page==='Online Players'&&<OnlinePlayersPage players={onlinePlayers} onlineCount={online} loadError={onlinePlayersError} selected={selectedOnlinePlayer} setSelected={setSelectedOnlinePlayer} refresh={()=>{setRefresh(x=>x+1)}} />}
        {page==='Broadcasts'&&<BroadcastPage announcements={announcements} form={form} updateForm={updateForm} applyTemplate={applyTemplate} submit={sendBroadcast} busy={busy} resend={resend} viewDetails={viewAnnouncement} />}
        {page==='Feedback'&&<FeedbackPage feedback={feedbackFiltered} allCount={feedback.length} unreadCount={unread} filter={filter} setFilter={setFilter} search={search} setSearch={setSearch} selected={selected} setSelected={setSelected} update={updateFeedback} loadMessages={loadFeedbackMessages} remove={async id=>{try{await request(`/admin/feedback/${id}`,{method:'DELETE'});setSelected(null);setRefresh(x=>x+1);notify('Feedback deleted')}catch(e){notify(e.message)}}}/>}
        {page==='Cloud & Cost'&&<CloudPage data={cloudOverview} refresh={()=>setRefresh(x=>x+1)}/>}
      </div>
    </main>
    {toast&&<div className="toast"><Check size={16}/>{toast}</div>}
  </div>
}

function CloudPage({data,refresh}){
 const cost=data?.cost||{};const metrics=data?.metrics||{};const backend=data?.backend||{};
 const database=metrics.database||{};
 const money=value=>value==null?'—':`${cost.currency||''} ${Number(value).toFixed(2)}`.trim();
 const metric=(value,suffix='')=>value==null?'—':`${Number(value).toLocaleString()}${suffix}`;
 return <><div className="page-heading"><div><div className="eyebrow">GOOGLE CLOUD <span className="eyebrow-line"/></div><h1>Cloud &amp; cost</h1><p className="subheading">Billing and live capacity for the game backend.</p></div><button className="secondary-button" onClick={refresh}><RefreshCw size={14}/> Refresh</button></div>
  {metrics.alerts?.length>0&&<div className="cloud-alert"><AlertTriangle size={18}/><div><b>Capacity needs review</b>{metrics.alerts.map(x=><p key={x}>{x}</p>)}</div></div>}
  <div className="cloud-section"><div className="panel-head"><div><h2>Month-to-date Google Cloud cost</h2><p>Billing export costs for this project</p></div><span className="table-count">{cost.period||'BigQuery billing export'}</span></div>
   {cost.available?<><div className="cloud-total">{money(cost.total)} <small>month to date</small></div><div className="table-scroll"><table><thead><tr><th>SERVICE</th><th>SKU</th><th>COST</th></tr></thead><tbody>{(cost.lineItems||[]).map((row,index)=><tr key={`${row.service}-${row.sku}-${index}`}><td>{row.service}</td><td>{row.sku}</td><td>{money(row.cost)}</td></tr>)}</tbody></table></div><p className="cloud-footnote">{cost.note} Export updated {cost.asOf?new Date(cost.asOf).toLocaleString():'—'}.</p></>:<div className="cloud-setup"><b>Billing export needs setup</b><p>{cost.message||'Enable Cloud Billing export to BigQuery and configure the export table on the backend.'}</p><small>Cloud Monitoring capacity data is available independently below.</small></div>}
  </div>
  <div className="cloud-section"><div className="panel-head"><div><h2>Backend load</h2><p>{backend.service||'Cloud Run'} · {backend.region||'Region unavailable'} · {metrics.sampleWindow||'Live metrics'}</p></div><span className={`status-tag ${metrics.status==='healthy'?'active':'ended'}`}><i/>{metrics.available?(metrics.status==='healthy'?'Healthy':'Review capacity'):'Metrics unavailable'}</span></div>
   {metrics.available?<div className="cloud-metrics">{[['CPU utilization',metric(metrics.cpuPercent,'%')],['Memory utilization',metric(metrics.memoryPercent,'%')],['Active instances',metric(metrics.instanceCount,` / ${backend.maxInstances??'—'}`)],['P95 concurrent requests',metric(metrics.maxConcurrentRequests,` / ${backend.concurrencyPerInstance??'—'}`)],['Requests · last 5 min',metric(metrics.requestsLastFiveMinutes)]].map(([label,value])=><div className="cloud-metric" key={label}><span>{label}</span><b>{value}</b></div>)}</div>:<div className="cloud-setup"><b>Live metrics unavailable</b><p>{metrics.message||'Configure Cloud Monitoring access for the backend runtime service account.'}</p></div>}
   <p className="cloud-footnote">Configured capacity: {backend.cpu||'—'} vCPU · {backend.memory||'—'} memory · maximum {backend.maxInstances??'—'} instances. Alerts recommend configuration changes; they do not scale the service automatically.</p>
  </div>
  <div className="cloud-section"><div className="panel-head"><div><h2>Cloud SQL resource use</h2><p>{backend.sqlInstance||'Cloud SQL instance'} · sampled by Cloud Monitoring</p></div></div>{database.available?<div className="cloud-metrics">{[['CPU utilization',metric(database.cpuPercent,'%')],['Memory utilization',metric(database.memoryPercent,'%')],['PostgreSQL connections',metric(database.connections)]].map(([label,value])=><div className="cloud-metric" key={label}><span>{label}</span><b>{value}</b></div>)}</div>:<div className="cloud-setup"><p>{database.message||'Cloud SQL metrics are unavailable.'}</p></div>}</div>
 </>;
}

function Login({onSubmit,busy,toast}){return <div className="login-screen"><div className="login-orbit orbit-a"/><div className="login-orbit orbit-b"/><form className="login-card" onSubmit={onSubmit}><div className="login-brand"><div className="brand-mark"><Gamepad2 size={22}/></div><span>LUDO WORLD <b>FREE</b></span></div><div className="login-kicker"><ShieldCheck size={14}/> SECURE ADMIN ACCESS</div><h1>Welcome back</h1><p>Sign in to your command center and keep the game moving.</p><label>Username<input name="username" autoComplete="username" placeholder="Your admin username" required/></label><label>Password<input name="password" type="password" autoComplete="current-password" placeholder="Enter your password" required/></label><button className="primary-button login-submit" disabled={busy}>{busy?'Signing in…':'Sign in'}<ChevronRight size={17}/></button><div className="login-foot"><span className="live-dot"/> Protected with JWT authentication</div>{toast&&<div className="login-error"><AlertTriangle size={15}/>{toast}</div>}</form><div className="login-copyright">LUDO WORLD FREE · ADMIN CONSOLE <span>v1.0</span></div></div>}

function Overview({online,unread,announcements,feedback,setPage}){
 const recent=announcements.slice(0,4);const active=announcements.filter(a=>a.active&&Date.parse(a.expiresAt)>Date.now()).length;
 return <>
  <div className="welcome-row"><div><div className="eyebrow">{new Intl.DateTimeFormat('en',{weekday:'long',month:'long',day:'numeric',year:'numeric'}).format(new Date()).toUpperCase()} <span className="eyebrow-line"/></div><h1>Good afternoon, <span>Admin</span> <span className="wave">✦</span></h1><p className="subheading">Here’s what’s happening across your game today.</p></div><button className="primary-button" onClick={()=>setPage('Broadcasts')}><Plus size={17}/> Create broadcast</button></div>
  <section className="stats-grid">
    <StatCard label="ONLINE PLAYERS" value={online.toLocaleString()} change="Live right now" icon={<Users size={18}/>} tone="cyan" trend="up"/>
    <StatCard label="ACTIVE BROADCASTS" value={active.toString().padStart(2,'0')} change={`${announcements.length} sent in total`} icon={<Radio size={18}/>} tone="amber"/>
    <StatCard label="UNREAD FEEDBACK" value={unread.toString().padStart(2,'0')} change="Needs your attention" icon={<MessageCircle size={18}/>} tone="purple" trend="down"/>
    <StatCard label="CLIENT CHANNEL" value="WSS + HTTP" change="Realtime and startup fetch" icon={<Smartphone size={18}/>} tone="green"/>
  </section>
  <section className="overview-grid">
   <div className="panel activity-panel"><div className="panel-head"><div><h2>Live player presence</h2><p>Distinct players across all backend instances</p></div><span className="select-chip"><span className="live-dot"/> Updating live</span></div><div className="chart-summary"><b>{online.toLocaleString()}</b><span className="trend-chip"><Activity size={12}/> WSS</span><small>currently connected</small></div><div className="presence-visual"><div className="presence-grid"/><div className="presence-line"/><span className="presence-point"/><div className="presence-copy"><span>Online players</span><b>Open Online Players to view profiles</b></div></div></div>
   <div className="panel platform-panel"><div className="panel-head"><div><h2>Client channels</h2><p>Reliable delivery at every launch</p></div><MoreHorizontal size={19} className="muted-icon"/></div><div className="channel-visual"><div className="channel-ring"><div><Radio size={21}/></div></div><b>Realtime ready</b><span>Persistent secure connection</span></div><div className="platform-legend"><div><i className="ios-dot"/><span>WebSocket / WSS</span><b>Live</b></div><div><i className="android-dot"/><span>HTTP startup fetch</span><b>Ready</b></div></div><div className="platform-note"><Activity size={14}/> Dashboard refreshes every 12 seconds</div></div>
  </section>
  <section className="bottom-grid"><div className="panel recent-panel"><div className="panel-head"><div><h2>Recent broadcasts</h2><p>Your latest player announcements</p></div><button className="text-link" onClick={()=>setPage('Broadcasts')}>View all <ArrowUpRight size={14}/></button></div>{recent.length?recent.map(a=><div className="recent-row" key={a.id}><div className={`announcement-icon ${a.category==='Urgent Alert'?'urgent':''}`}>{categoryIcon[a.category]||'📣'}</div><div className="recent-copy"><b>{a.title}</b><span>{a.category} · {fmtDate(a.createdAt)}</span></div><div className={`status-tag ${a.active&&Date.parse(a.expiresAt)>Date.now()?'active':'ended'}`}><i/>{a.active&&Date.parse(a.expiresAt)>Date.now()?'Active':'Ended'}</div><div className="received"><Users size={13}/>{a.receivedCount}</div></div>):<EmptyState icon={<Radio/>} text="Your broadcasts will show up here."/>}</div>
   <div className="panel inbox-panel"><div className="panel-head"><div><h2>Feedback inbox</h2><p>Latest from your players</p></div><button className="text-link" onClick={()=>setPage('Feedback')}>Open inbox <ArrowUpRight size={14}/></button></div>{feedback.filter(f=>f.status==='unread').slice(0,3).length?feedback.filter(f=>f.status==='unread').slice(0,3).map(f=><div className="inbox-row" key={f.id}><div className={`avatar player-avatar ${f.platform==='iOS'?'ios-avatar':''}`}>{f.playerName.slice(0,1).toUpperCase()}</div><div className="inbox-copy"><div><b>{f.playerName}</b><span className={`platform-badge ${f.platform==='iOS'?'ios-badge':''}`}>{f.platform}</span></div><p>{f.message}</p><small>{f.category} · {fmtDate(f.createdAt)}</small></div><span className="unread-dot"/></div>):<EmptyState icon={<CheckCheck/>} text="You're all caught up."/>}</div></section>
 </>
}
function OnlinePlayersPage({players,onlineCount,loadError,selected,setSelected,refresh}){
 return <>
  <div className="page-heading"><div><div className="eyebrow">LIVE GAME PRESENCE <span className="eyebrow-line"/></div><h1>Online players <span className="title-count">{onlineCount}</span></h1><p className="subheading">Distinct players with a live game connection across all backend instances.</p></div><button className="secondary-button" onClick={refresh}><RefreshCw size={14}/> Refresh list</button></div>
  <div className={`online-players-layout ${selected?'has-selection':''}`}>
   <section className="panel online-player-list"><div className="online-list-head"><div><h2>Connected players</h2><p>Presence refreshes every 12 seconds</p></div><span className="broadcast-count"><span className="live-dot"/>{onlineCount} online</span></div>
    {loadError?<EmptyState icon={<AlertTriangle/>} text={loadError}/>:players.length?players.map(player=><button key={player.playerId} className={`online-player-row ${selected?.playerId===player.playerId?'current':''}`} onClick={()=>setSelected(player)}><div className="online-avatar">{player.avatarUrl?<img src={player.avatarUrl} alt=""/>:<span>{(player.displayName||'P').slice(0,1).toUpperCase()}</span>}</div><div className="online-player-main"><div className="online-player-title"><b>{player.displayName||'Unknown player'}</b><span><i className="live-dot"/> Online</span></div><small>ID {player.playerId}</small><div className="online-player-sub">{[player.countryFlag,player.country].filter(Boolean).join(' ')||'Location not set'} · Last active {fmtMaybeDate(player.lastSeenAt)}</div></div><ChevronRight size={15}/></button>):<EmptyState icon={<Users/>} text="No active player connections right now."/>}
   </section>
   {selected&&<aside className="panel online-player-detail"><div className="online-detail-head"><div><span className="detail-caption">PLAYER PROFILE</span><button onClick={()=>setSelected(null)} className="icon-button" aria-label="Close player details"><X size={16}/></button></div><div className="online-detail-profile"><div className="online-avatar large">{selected.avatarUrl?<img src={selected.avatarUrl} alt=""/>:<span>{(selected.displayName||'P').slice(0,1).toUpperCase()}</span>}</div><div><h2>{selected.displayName||'Unknown player'}</h2><span><i className="live-dot"/> Online now</span></div></div></div>
    <div className="online-detail-body"><div className="online-id-block"><span>PLAYER ID</span><b>{selected.playerId}</b></div><div className="online-detail-grid"><div><span>COUNTRY</span><b>{[selected.countryFlag,selected.country].filter(Boolean).join(' ')||'Not set'}</b></div><div><span>SIGN IN</span><b>{selected.authProvider||'Not available'}</b></div><div><span>ACTIVE CONNECTIONS</span><b>{Number(selected.connectionCount||1).toLocaleString()}</b></div><div><span>PREFERRED MODE</span><b>{selected.preferredGameType||'Not set'}</b></div><div><span>MOST PLAYED MODE</span><b>{selected.mostPlayedGameType||'Not set'}</b></div><div><span>CONNECTED SINCE</span><b>{fmtMaybeDate(selected.connectedAt)}</b></div><div><span>LAST HEARTBEAT</span><b>{fmtMaybeDate(selected.lastSeenAt)}</b></div><div><span>ACCOUNT CREATED</span><b>{fmtMaybeDate(selected.accountCreatedAt)}</b></div></div></div>
   </aside>}
  </div>
 </>
}
function StatCard({label,value,change,icon,tone,trend}){return <div className="stat-card"><div className="stat-top"><span>{label}</span><div className={`stat-icon ${tone}`}>{icon}</div></div><div className="stat-value">{value}</div><div className="stat-foot">{trend&&<i className={trend==='up'?'trend-up':'trend-down'}>{trend==='up'?<ArrowUpRight size={13}/>:<ArrowDownRight size={13}/>}</i>}<span>{change}</span></div></div>}
function EmptyState({icon,text}){return <div className="empty-state"><span>{icon}</span>{text}</div>}

function BroadcastPage({announcements,form,updateForm,applyTemplate,submit,busy,resend,viewDetails}){
 const [scope,setScope]=useState('Active');
 const [selected,setSelected]=useState(null);
 const isActive=a=>a.active&&Date.parse(a.expiresAt)>Date.now();
 const active=announcements.filter(isActive).length;
 const visible=announcements.filter(a=>scope==='All'||(scope==='Active'?isActive(a):!isActive(a)));
 const inspect=async a=>{try{setSelected(await viewDetails(a))}catch(e){window.alert(e.message)}};
 const status=a=>isActive(a)?'Active':'Expired';
 return <><div className="page-heading"><div><div className="eyebrow">PLAYER COMMUNICATION <span className="eyebrow-line"/></div><h1>Announcements</h1><p className="subheading">Publish once. Players receive it in their mailbox, even if they return later.</p></div><div className="broadcast-count"><span className="live-dot"/><b>{active}</b> active right now</div></div>
  <div className="composer-grid"><form className="panel composer" onSubmit={submit}><div className="panel-title"><div className="panel-title-icon"><Radio size={18}/></div><div><h2>Compose announcement</h2><p>Send a persistent message to player mailboxes.</p></div></div>
    <div className="field-label-row"><label className="field-label" htmlFor="category">Category</label></div><select id="category" value={form.category} onChange={e=>applyTemplate(e.target.value)}>{['Maintenance Break','New Feature','Special Event','Urgent Alert'].map(c=><option key={c}>{c}</option>)}</select>
    <label className="field-label">Quick templates</label><div className="template-row"><button type="button" className={`template-card ${form.category==='Maintenance Break'?'template-selected':''}`} onClick={()=>applyTemplate('Maintenance Break')}><span>🛠️</span><div><b>Maintenance</b><small>Schedule an update</small></div><ChevronRight size={15}/></button><button type="button" className={`template-card ${form.category==='New Feature'?'template-selected':''}`} onClick={()=>applyTemplate('New Feature')}><span>✨</span><div><b>New feature</b><small>Share what’s new</small></div><ChevronRight size={15}/></button></div>
    <label className="field-label" htmlFor="title">Announcement title <span>MAX 50</span></label><div className="input-count"><input id="title" maxLength="50" value={form.title} onChange={e=>updateForm('title',e.target.value)} placeholder="Give your announcement a title" required/><small>{form.title.length}/50</small></div>
    <label className="field-label" htmlFor="message">Message <span>MAX 200</span></label><div className="input-count textarea-count"><textarea id="message" maxLength="200" rows="3" value={form.message} onChange={e=>updateForm('message',e.target.value)} placeholder="What should your players know?" required/><small>{form.message.length}/200</small></div>
    <div className="form-two"><div><label className="field-label">Available for</label><select value={form.ttlSeconds} onChange={e=>updateForm('ttlSeconds',Number(e.target.value))}><option value="3600">1 hour</option><option value="86400">24 hours</option><option value="604800">7 days</option></select></div><div className="delivery-note"><Users size={15}/><span>Saved to each player's mailbox</span></div></div>
    <div className="composer-actions"><span><ShieldCheck size={14}/> Players sync on launch and resume</span><button className="primary-button" disabled={busy||!form.title||!form.message}><Send size={15}/>{busy?'Publishing…':'Publish announcement'}</button></div>
   </form><div className="preview-column"><div className="preview-title"><div><h2>Mailbox preview</h2><p>How this announcement appears in-game</p></div><span><span className="live-dot"/> IN GAME</span></div><GamePreview form={form}/><div className="preview-tip"><Sparkles size={16}/><div><b>Persistent delivery</b><p>WebSocket notifies active games. Startup and foreground sync recover missed messages.</p></div></div></div></div>
  <div className="panel history-panel"><div className="panel-head"><div><h2>Announcement mailbox</h2><p>Published notices and their expiration times</p></div><span className="table-count">{announcements.length} total</span></div><div className="feedback-toolbar"><div className="filter-tabs">{['Active','Expired','All'].map(tab=><button key={tab} className={scope===tab?'active':''} onClick={()=>setScope(tab)}>{tab}{tab==='Active'&&<span>{active}</span>}</button>)}</div></div><div className="table-scroll"><table><thead><tr><th>ANNOUNCEMENT ID</th><th>TITLE</th><th>MESSAGE</th><th>PUBLISHED</th><th>EXPIRES</th><th>STATUS</th><th/></tr></thead><tbody>{visible.map(a=><tr key={a.id}><td><code title={a.id}>{a.id.slice(0,8)}…</code></td><td><div className="table-title"><div className="announcement-icon">{categoryIcon[a.category]||'📣'}</div><div><b>{a.title}</b><small>{a.category}</small></div></div></td><td className="announcement-preview-cell">{a.message}</td><td>{fmtDate(a.createdAt)}</td><td>{fmtDate(a.expiresAt)}</td><td><span className={`status-tag ${isActive(a)?'active':'ended'}`}><i/>{status(a)}</span></td><td><div className="row-actions"><button title="View details" onClick={()=>inspect(a)}><CircleHelp size={14}/></button><button title="Publish again as a new announcement" onClick={()=>resend(a)}><Send size={14}/></button></div></td></tr>)}</tbody></table>{visible.length===0&&<EmptyState icon={<Radio/>} text={scope==='Active'?'No active announcements. Publish one above.':'No announcements in this view.'}/>}</div></div>
  {selected&&<div className="announcement-detail-backdrop" onClick={()=>setSelected(null)}><section className="announcement-detail panel" onClick={e=>e.stopPropagation()}><button className="icon-button announcement-detail-close" onClick={()=>setSelected(null)}><X size={18}/></button><div className="eyebrow">ANNOUNCEMENT DETAILS <span className="eyebrow-line"/></div><h2>{selected.title}</h2><p>{selected.message}</p><dl><div><dt>ID</dt><dd>{selected.id}</dd></div><div><dt>Created</dt><dd>{fmtMaybeDate(selected.createdAt)}</dd></div><div><dt>Expires</dt><dd>{fmtMaybeDate(selected.expiresAt)}</dd></div><div><dt>Status</dt><dd>{status(selected)}</dd></div></dl></section></div>}
 </>
}
function GamePreview({form}){return <div className="game-preview"><div className="phone-status"><span>9:41</span><span>◉ ◉ ▰</span></div><div className="game-top"><div className="tiny-brand"><Gamepad2 size={13}/></div><b>LUDO WORLD <span>FREE</span></b><div className="coin-pill">◉ 4.8K</div></div><div className="game-body"><div className="game-emblem"><div className="board-grid"><i/><i/><i/><i/></div><span>✦</span></div><div className="game-label">PLAYER MAILBOX</div><div className="mailbox-preview-card"><div className="mailbox-preview-icon">✉</div><div><b>{form.title||'Your title goes here'}</b><small>{form.message||'Your message will appear here for players.'}</small><em>NEW MESSAGE</em></div><span>›</span></div><div className="game-buttons"><span>ONLINE</span><span>TEAM UP</span><span>FRIENDS</span></div></div><div className="game-tabs"><span>⌂<small>HOME</small></span><span>▢<small>LIVE CHAT</small></span></div><div className="phone-home"/></div>}

function FeedbackPage({feedback,allCount,unreadCount,filter,setFilter,search,setSearch,selected,setSelected,update,loadMessages,remove}){
 const tabs=['All','Unread','Bug Report','Feature Request','Resolved'];
 return <><div className="page-heading"><div><div className="eyebrow">PLAYER VOICE <span className="eyebrow-line"/></div><h1>Feedback inbox {allCount>0&&<span className="title-count">{allCount}</span>}</h1><p className="subheading">Listen to your community and make every game better.</p></div><button className="secondary-button" onClick={()=>setFilter('Unread')}><MessageSquare size={15}/> {allCount} total messages</button></div><div className={`feedback-layout ${selected?'has-selection':''}`}><div className="panel feedback-list-panel"><div className="feedback-toolbar"><div className="filter-tabs">{tabs.map(t=><button key={t} className={filter===t?'active':''} onClick={()=>setFilter(t)}>{t}{t==='Unread'&&<span>{unreadCount}</span>}</button>)}</div><div className="search-box"><Search size={15}/><input value={search} onChange={e=>setSearch(e.target.value)} placeholder="Search feedback..."/></div></div><div className="feedback-list">{feedback.map(f=><FeedbackRow key={f.id} item={f} selected={selected?.id===f.id} onClick={()=>{setSelected(f);if(f.status==='unread')update(f.id,{status:'read'}).catch(()=>{})}}/>)}{feedback.length===0&&<EmptyState icon={<MessageCircle/>} text="No feedback matches this filter."/>}</div><div className="list-footer">Showing <b>{feedback.length}</b> of <b>{allCount}</b> messages <span><button><ChevronLeft size={15}/></button><button><ChevronRight size={15}/></button></span></div></div>{selected&&<FeedbackDetail item={selected} close={()=>setSelected(null)} update={update} loadMessages={loadMessages} remove={remove}/>}</div></>
}
function FeedbackRow({item,selected,onClick}){return <button className={`feedback-row ${selected?'current':''}`} onClick={onClick}><div className={`avatar player-avatar ${item.platform==='iOS'?'ios-avatar':''}`}>{item.playerName.slice(0,1).toUpperCase()}</div><div className="feedback-row-main"><div className="feedback-meta"><b>{item.playerName}</b><span className={`platform-badge ${item.platform==='iOS'?'ios-badge':''}`}>{item.platform}</span><span className="player-id">ID {item.playerId}</span><time>{fmtDate(item.createdAt)}</time></div><div className="feedback-message">{item.message}</div><div className="feedback-submeta"><span className={`feedback-category ${item.category==='Bug Report'?'bug':item.category==='Feature Request'?'feature':item.category==='Payment/Coins'?'payment':''}`}>{item.category}</span><span>v{item.appVersion}</span>{item.status==='resolved'&&<span className="resolved-mini"><Check size={11}/> Resolved</span>}</div></div>{item.status==='unread'&&<span className="unread-dot"/>}</button>}
function FeedbackDetail({item,close,update,loadMessages,remove}){
 const [note,setNote]=useState(item.adminNote||'');
 const [reply,setReply]=useState('');
 const [messages,setMessages]=useState([]);
 const [loadingMessages,setLoadingMessages]=useState(true);
 const [saving,setSaving]=useState(false);
 useEffect(()=>setNote(item.adminNote||''),[item.id,item.adminNote]);
 useEffect(()=>{
  let active=true;
  setLoadingMessages(true);
  setMessages([]);
  const refresh=async()=>{
   try{
    const rows=await loadMessages(item.id);
    if(!active)return;
    setMessages(rows);
    setLoadingMessages(false);
   }catch(error){if(active)setLoadingMessages(false)}
  };
  refresh();
  const timer=setInterval(refresh,5000);
  return()=>{active=false;clearInterval(timer)};
 },[item.id,loadMessages]);
 const saveNote=async()=>{setSaving(true);try{await update(item.id,{adminNote:note})}finally{setSaving(false)}};
 const sendReply=async()=>{if(!reply.trim())return;setSaving(true);try{await update(item.id,{reply});setReply('');await loadMessages(item.id).then(setMessages)}finally{setSaving(false)}};
 const fmtMessageTime=value=>{const time=Date.parse(value);return Number.isNaN(time)?'':new Intl.DateTimeFormat(undefined,{dateStyle:'medium',timeStyle:'short'}).format(time)};
 return <aside className="panel detail-panel">
  <div className="detail-head"><div><span className="detail-caption">MESSAGE DETAILS</span><button onClick={close} className="icon-button close-detail"><X size={17}/></button></div><div className="detail-profile"><div className={`avatar detail-avatar ${item.platform==='iOS'?'ios-avatar':''}`}>{item.playerName.slice(0,1).toUpperCase()}</div><div><h2>{item.playerName}</h2><span className="player-id">Player ID · {item.playerId}</span></div><span className={`platform-badge ${item.platform==='iOS'?'ios-badge':''}`}>{item.platform}</span></div></div>
  <div className="detail-scroll"><div className="detail-meta-grid"><div><span>CATEGORY</span><b>{item.category}</b></div><div><span>APP VERSION</span><b>{item.appVersion}</b></div><div><span>RECEIVED</span><b>{fmtDate(item.createdAt)}</b></div><div><span>STATUS</span><b className={item.status==='resolved'?'green-text':''}>{item.status}</b></div></div>
   <section className="feedback-thread"><div className="thread-title"><MessageCircle size={14}/> Conversation history</div>{loadingMessages?<div className="thread-empty">Loading messages…</div>:messages.length===0?<div className="thread-empty">No conversation messages yet.</div>:messages.map(message=><article key={message.id} className={`thread-message ${message.sender==='ADMIN'?'thread-admin':'thread-player'}`}><div className="thread-message-meta"><b>{message.sender==='ADMIN'?'Ludo Support':item.playerName}</b><time>{fmtMessageTime(message.createdAt)}</time></div><p>{message.message}</p></article>)}</section>
   <div className="reply-compose"><label className="field-label">Reply to player <small>sent live to the game when connected</small></label><textarea rows="3" maxLength="500" value={reply} onChange={e=>setReply(e.target.value)} placeholder="Write a personal reply…"/><button className="primary-button" onClick={sendReply} disabled={saving||!reply.trim()}><Send size={14}/> Send reply</button></div>
   <div className="note-compose"><label className="field-label">Internal note <small>only visible to your team</small></label><textarea rows="3" maxLength="2000" value={note} onChange={e=>setNote(e.target.value)} placeholder="Add context for your team…"/><button className="secondary-button save-note" onClick={saveNote} disabled={saving}><Check size={14}/> Save note</button></div>
  </div>
  <div className="detail-actions"><button className="delete-action" onClick={()=>remove(item.id)}><Trash2 size={14}/> Delete</button>{item.status!=='resolved'?<button className="resolve-button" onClick={()=>update(item.id,{status:'resolved'})}><CheckCheck size={15}/> Mark resolved</button>:<button className="resolve-button" onClick={()=>update(item.id,{status:'read'})}>Reopen feedback</button>}</div>
 </aside>
}

createRoot(document.getElementById('root')).render(<App/>);
