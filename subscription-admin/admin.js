const el = id => document.getElementById(id);
let token = '';
function validClientConfiguration(url, key) {
  try {
    const uri = new URL(url);
    if (uri.protocol !== 'https:' || !uri.hostname || uri.username ||
        uri.password || uri.search || uri.hash || uri.pathname !== '/') return false;
    if (/^sb_publishable_[A-Za-z0-9_-]+$/.test(key)) return true;
    const parts = key.split('.');
    if (parts.length !== 3 || parts.some(part => !part)) return false;
    const payload = JSON.parse(atob(parts[1].replace(/-/g, '+').replace(/_/g, '/')));
    return payload?.role === 'anon';
  } catch {
    return false;
  }
}
async function call(path, body) {
  if (typeof SUPABASE_URL !== 'string' || !SUPABASE_URL ||
      typeof SUPABASE_ANON_KEY !== 'string' ||
      !validClientConfiguration(SUPABASE_URL, SUPABASE_ANON_KEY)) {
    throw Error('انسخ config.example.js إلى config.js واضبط رابط HTTPS للمشروع والمفتاح العام فقط.');
  }
  const res = await fetch(SUPABASE_URL.replace(/\/+$/, '') + '/' + path, {method:'POST', redirect:'error', headers:{
    apikey:SUPABASE_ANON_KEY, ...(token && {Authorization:'Bearer ' + token}), 'Content-Type':'application/json'
  }, body:JSON.stringify(body)});
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    if ([401,403].includes(res.status)) reset();
    throw Error(data.message || 'تعذر تنفيذ الطلب. راجع بيانات الدخول وصلاحية المسؤول.');
  }
  return data;
}
function reset() {
  token=''; el('login').hidden=false; el('consolePanel').hidden=true;
  el('records').replaceChildren(); el('otp').value=''; el('notice').textContent='';
}
const admin = body => call('functions/v1/subscription-admin', body);
function handle(id, fn, event='submit') {
  el(id).addEventListener(event,async e=>{
    e.preventDefault();
    const buttons = [...document.querySelectorAll('button')];
    buttons.forEach(b=>b.disabled=true);
    try {el('notice').textContent=await fn() || '';}
    catch(err){el('notice').textContent=err.message;}
    finally{buttons.forEach(b=>b.disabled=false);}
  });
}
function table(title, headers, rows) {
  const h=document.createElement('h3'); h.textContent=title;
  const t=document.createElement('table');
  for(const [index,row] of [headers,...rows].entries()){
    const tr=t.insertRow();
    for(const value of row){const cell=document.createElement(index?'td':'th'); cell.textContent=value; tr.append(cell);}
  }
  el('records').append(h,t);
}
const date = value=>new Date(value).toLocaleString('ar-EG');
const plans={monthly:'شهر',half:'٦ شهور',year:'سنة',free:'منحة'};
async function load(){
  const result=await admin({action:'list',email:el('query').value});
  el('records').replaceChildren();
  table('الاشتراكات',['الإيميل','الاسم','الباقة','تاريخ الانتهاء'],result.subscriptions.map(s=>[s.email,s.name,plans[s.plan],date(s.expires_at)]));
  table('أكواد التفعيل',['الإيميل','الباقة','الإصدار','الحالة'],result.codes.map(c=>[c.email,plans[c.plan],date(c.issued_at),c.used_at?'مستخدم':c.cancelled_at?'ملغى':Date.parse(c.valid_until)<=Date.now()?'منتهي':'بانتظار التفعيل']));
  table('الدفعات والمنح',['الإيميل','الباقة','المبلغ بالجنيه','التاريخ'],result.payments.map(p=>[p.email,plans[p.kind],p.amount_egp,date(p.paid_at)]));
}
handle('send',async()=>{await call('auth/v1/otp',{email:el('adminEmail').value,create_user:false});el('verify').hidden=false;return 'راجع بريدك لكود الدخول.';});
handle('verify',async()=>{const s=await call('auth/v1/verify',{email:el('adminEmail').value,token:el('otp').value,type:'email'});token=s.access_token;await load();el('login').hidden=true;el('consolePanel').hidden=false;});
handle('search',load);
el('issue').elements.plan.onchange=e=>el('daysLabel').hidden=e.target.value!=='free';
handle('issue',async()=>{await admin({action:'issue',...Object.fromEntries(new FormData(el('issue')))});await load();return 'تم إرسال كود التفعيل إلى بريد المشترك.';});
handle('revoke',async()=>{const email=el('query').value.trim();if(!email) throw Error('أدخل إيميل المشترك المراد إلغاؤه.');if(confirm('إلغاء الاشتراك وأكواد التفعيل المعلقة لـ '+email+'؟')){await admin({action:'revoke',email});await load();return 'تم إلغاء الاشتراك.';}},'click');
el('logout').onclick=reset;
