(() => {
  'use strict';
  const paths = {
    phone:'M22 16.9v3a2 2 0 0 1-2.2 2 20 20 0 0 1-8.7-3.1 20 20 0 0 1-6-6 20 20 0 0 1-3.1-8.7A2 2 0 0 1 4 2h3a2 2 0 0 1 2 1.7c.1 1 .3 2 .7 2.9a2 2 0 0 1-.5 2.1L8 10a16 16 0 0 0 6 6l1.3-1.2a2 2 0 0 1 2.1-.5c.9.4 1.9.6 2.9.7a2 2 0 0 1 1.7 1.9Z',
    car:'M5 17H3v-6l2-6h14l2 6v6h-2M5 17h14M5 17v3M19 17v3M3 11h18M7 14h1m8 0h1',
    drive:'M4 20V8l3-4h10l3 4v12M4 10h16M8 16h.01M16 16h.01M8 20v-3h8v3',
    activity:'M4 20V13h4v7M10 20V8h4v12M16 20V3h4v17',
    user:'M20 21v-2a7 7 0 0 0-14 0v2M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8',
    pin:'M20 10c0 6-8 12-8 12S4 16 4 10a8 8 0 1 1 16 0M15 10a3 3 0 1 0-6 0 3 3 0 0 0 6 0',
    arrow:'m9 5 7 7-7 7',
    gps:'m21 3-7 18-3-8-8-3 18-7Z',
    bank:'m3 8 9-5 9 5M3 10h18M5 10v9M10 10v9M15 10v9M20 10v9M3 21h18',
    shield:'m12 3 8 4v6c0 5-8 9-8 9s-8-4-8-9V7l8-4Zm-4 9 3 3 5-6',
    clock:'M12 8v5l3 2M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0',
    star:'m12 3 3 6 7 1-5 5 1 7-6-3-6 3 1-7-5-5 7-1 3-6',
  };
  const icon = name => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${paths[name] || paths.car}"/></svg>`;
  const esc = text => String(text ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const initials = name => String(name || 'Z').split(/\s+/).slice(0,2).map(s=>s[0] || '').join('').toUpperCase();
  let messages = {}, places = [];
  function text(key, ...values) {
    const message = messages[key] || key;
    let index = 0;
    return values.length ? message.replace(/%[s%]/g, match => match === '%%' ? '%' : String(values[index++])) : message;
  }
  const html = (key, ...values) => esc(text(key, ...values));
  let state=null,view='ride',category=null,destination=null,quote=null,quoteToken=0,pending=false,refreshing=false,booted=false,bioDraft=null,avatarDraft=null,avatarIdDraft=undefined,priceDraft=null,selectedDriver=null,ratingCandidate=null,toastTimer;
  const resource = () => /^[\w-]+$/.test(window.name) ? window.name : (typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'tn_zapp');
  const money = n => `${state?.currency || '$'}${Number(n || 0).toLocaleString(text('format_locale'),{minimumFractionDigits:2,maximumFractionDigits:2})}`;
  const km = n => Number(n || 0).toLocaleString(text('format_locale'),{maximumFractionDigits:1})+' km';
  async function nui(name,data={}) {
    const response=await fetch(`https://${resource()}/${name}`,{method:'POST',headers:{'Content-Type':'application/json; charset=UTF-8'},body:JSON.stringify(data)});
    if(!response.ok)throw Error(text('unavailable'));
    const result=await response.json();if(!result?.ok)throw Error(result?.error || text('retry'));return result;
  }
  function toast(message){const el=document.querySelector('#toast');el.textContent=message;el.classList.add('visible');clearTimeout(toastTimer);toastTimer=setTimeout(()=>el.classList.remove('visible'),4500);}
  function setState(next){if(state?.active?.role==='passenger')ratingCandidate=state.active.id;state={...next,drivers:Array.isArray(next.drivers)?next.drivers:[],requests:Array.isArray(next.requests)?next.requests:[],history:Array.isArray(next.history)?next.history:[],categories:Array.isArray(next.categories)?next.categories:[]};if (!state.categories.some(tier => tier.id === category)) category=state.categories[0]?.id;
    document.documentElement.style.setProperty('--accent',state.accent || '#E1AC10');render();if(ratingCandidate&&!state.active){const ride=state.history.find(r=>r.id===ratingCandidate);if(ride){ratingCandidate=null;if(ride.status==='completed'&&!ride.rating)promptRating(ride);}}}
  async function refresh(){if(refreshing || !booted)return;refreshing=true;try{const result=await nui('Zapp:Action',{action:'snapshot',data:{}});setState(result.state);}catch(e){if(!state)document.querySelector('#content').innerHTML=`<div class="empty">${icon('car')}<strong>${html('not_ready')}</strong><p>${esc(e.message)}</p><button class="secondary" data-action="refresh">${html('try_again')}</button></div>`;}finally{refreshing=false;}}
  async function action(name,data={}){if(pending)return false;pending=true;render();try{const result=await nui('Zapp:Action',{action:name,data});if(result.state)setState(result.state);return result;}catch(e){toast(e.message);return false;}finally{pending=false;render();}}
  async function updateQuote(){const token=++quoteToken;quote=null;render();if(!destination)return;try{if(!selectedDriver)selectedDriver=state.drivers.find(d=>d.category===category)?.id||null;const result=await nui('Zapp:Action',{action:'quote',data:{category,driverId:selectedDriver??undefined,destination:destination.coords,destinationLabel:destination.label}});if(token===quoteToken){quote=result.quote;render();}}catch(e){if(token===quoteToken)toast(e.message);}}
  function segmented(scope){return `<div class="segmented" aria-label="${html('vehicle_class')}">${(state.categories || []).map(c=>`<button data-action="category" data-category="${esc(c.id)}" data-scope="${scope}" class="${c.id===category?'active':''}" ${pending || scope==='drive' && state.online?'disabled':''}>${esc(c.label)}</button>`).join('')}</div>`;}
  function imageUrl(value){try{const raw=String(value||'').trim();if(!raw||raw.length>2048||/[\s<>"\\]/.test(raw))return '';const url=new URL(raw);return url.protocol==='https:'&&!url.username&&!url.password?url.href:'';}catch{return '';}}
  function avatar(name,url){const src=imageUrl(url);return '<div class="avatar"><span>'+esc(initials(name))+'</span>'+(src?'<img src="'+esc(src)+'" alt="'+html('profile_photo_of', name)+'" referrerpolicy="no-referrer">':'')+'</div>';}
  document.addEventListener('error',event=>{if(event.target.matches?.('.avatar img'))event.target.remove();},true);
  function driverCard(driver){const tier=state.categories.find(c=>c.id===driver.category);return `<div class="driver-card">${avatar(driver.name,driver.avatar)}<div class="driver-info"><h3>${esc(driver.name)}</h3><p>${esc(driver.vehicle || text('vehicle_generic'))}${driver.ratings!=null?' · '+(driver.ratings?`★ ${Number(driver.rating).toLocaleString(text('format_locale'),{minimumFractionDigits:1,maximumFractionDigits:1})}`:html('new_driver')):''}${driver.minutes!=null?' · '+html('arrival_estimate', Number(driver.minutes)):''}</p></div><div class="driver-price">${esc(state.currency||'$')}${Number(driver.rate??tier?.rate??0).toLocaleString(text('format_locale'),{maximumFractionDigits:0})}/km</div></div>`;}
  function route(ride){return `<div class="route"><div><small>${html('pickup')}</small><strong>${esc(ride.pickupLabel || text('passenger_location'))}</strong></div><div><small>${html('destination')}</small><strong>${esc(ride.destinationLabel || text('gps_destination'))}</strong></div></div>`;}

  function activeRide(){
    const r=state.active,driver=r.role==='driver';
    const progress=['requested','accepted','arrived','riding','settling'].indexOf(r.status);
    const controls={accepted:['arrive',html('confirm_arrival')],arrived:['start',html('start_ride')],riding:['finish',html('finish_ride')]};
    const control=driver&&controls[r.status];
    return '<h1>'+ (driver?html('current_ride'):html('your_ride')) +'</h1>'+
      '<p class="ride-status">'+html('status_' + r.status)+'</p>'+
      '<div class="steps">'+[0,1,2,3].map(i=>'<i class="'+(i<=progress?'done':'')+'"></i>').join('')+'</div>'+
      (r.driverName&&!driver?driverCard({name:r.driverName,vehicle:r.vehicle,category:r.category,avatar:r.driverAvatar,rate:r.rate}):'')+
      '<div class="card">'+(driver?'<div class="passenger">'+avatar(r.passengerName,r.passengerAvatar)+'<h3>'+esc(r.passengerName)+'</h3></div>':'')+
      (r.plate?'<span class="plate">'+esc(r.plate)+'</span>':'')+route(r)+
      '<div class="fare-row"><span>'+html('fixed_fare')+' · '+html('distance_estimate', km(r.distance))+'</span><b>'+money(r.fare)+'</b></div></div>'+
      (driver&&r.status!=='settling'?'<button class="secondary" data-action="navigate" data-target="'+(r.status==='riding'?'destination':'pickup')+'">'+icon('gps')+(r.status==='riding'?html('navigate_destination'):html('navigate_pickup'))+'</button>':'')+
      (driver&&r.status==='arrived'?'<p class="inline-note">'+html('start_when_seated')+'</p>':'')+
      (control?'<button class="primary" data-action="'+control[0]+'">'+control[1]+'</button>':'')+
      (['accepted','arrived','riding'].includes(r.status)?'<button class="secondary" data-action="call" '+(pending?'disabled':'')+'>'+icon('phone')+(driver?html('call_passenger'):html('call_driver'))+'</button>':'')+
      (r.status==='requested'?'<p class="inline-note">'+html('accept_notice')+'</p>':'')+
      (!['settling','reserving'].includes(r.status)?'<button class="quiet cancel-link" data-action="cancel">'+(r.status==='requested'?html('withdraw_request'):html('cancel_ride'))+'</button>':'');
  }
  function rideView(){
    if(state.active)return activeRide();
    const drivers=state.drivers.filter(d=>d.category===category);
    return '<h1>'+html('book_ride')+'</h1>'+segmented('ride')+
      '<section class="booking"><button class="destination" data-action="places">'+icon('pin')+
      '<span><strong>'+esc(destination?.label||text('where_to'))+'</strong><small>'+(destination?html('change_destination'):html(places.length ? 'pick_destination_help' : 'pick_waypoint_help'))+'</small></span><span class="arrow">›</span></button>'+
      (quote?'<div class="quote"><small>'+html('distance_estimate', km(quote.distance))+'</small><div><em>'+html('fixed_fare')+'</em><strong>'+money(quote.fare)+'</strong></div></div>':'')+'</section>'+
      '<div class="section-heading"><h2>'+html('nearby_drivers')+'</h2>'+(drivers.length?'<span>'+html('available_count', drivers.length)+'</span>':'')+'</div>'+
      (drivers.length?drivers.slice(0,10).map(d=>'<button class="driver-choice '+(d.id&&d.id===selectedDriver?'selected':'')+'" data-action="select-driver" data-id="'+Number(d.id)+'" '+(pending?'disabled':'')+'>'+driverCard(d)+'</button>').join(''):'<div class="empty"><strong>'+html('no_drivers')+'</strong><p>'+html('request_without_driver')+'</p></div>')+
      '<button class="primary" data-action="request" '+(pending||state.online||destination&&!quote?'disabled':'')+'>'+icon('car')+(destination?html('request_ride'):html('pick_destination'))+'</button>'+
      (state.online?'<p class="inline-note">'+html('go_offline_to_book')+'</p>':'');
  }
  function tipSummary(r){if(r.tipState==='paid')return '<p class="tip-summary">'+html('tip_value', money(r.tip))+'</p>';if(r.tipState==='paying'||r.tipState==='charging')return '<p class="tip-summary">'+html('tip_wait')+'</p>';return r.role==='passenger'&&r.status==='completed'?'<button class="secondary" data-action="open-tip" data-id="'+Number(r.id)+'">'+html('give_tip')+'</button>':'';}
  function promptTip(ride){if(!ride||ride.tip>0||ride.tipState&&ride.tipState!=='none'){closeModal();return;}document.querySelector('#modal').innerHTML='<section class="sheet tip-prompt"><div class="sheet-head"><h2>'+html('give_tip')+'</h2><button data-action="close-modal" aria-label="'+html('close')+'">×</button></div><p>'+(ride.name?html('tip_for', ride.name):html('tip_for_driver'))+'</p><div class="tip-options">'+[5,10,20].map(n=>'<button class="secondary" data-action="tip" data-id="'+Number(ride.id)+'" data-amount="'+n+'">'+html('tip_preset', n, state.currency)+'</button>').join('')+'</div><label class="field-label" for="tip-amount">'+html('custom_amount')+'</label><div class="tip-custom"><input id="tip-amount" inputmode="numeric" type="text" maxlength="5" placeholder="'+html('amount')+'" aria-label="'+html('tip_amount')+'"><span>'+esc(state.currency)+'</span></div><button class="primary" data-action="tip" data-id="'+Number(ride.id)+'">'+html('send_tip')+'</button><button class="quiet cancel-link" data-action="close-modal">'+html('skip_tip')+'</button></section>';}
  function promptRating(ride){document.querySelector('#modal').innerHTML='<section class="sheet rating-prompt"><h2>'+html('how_was_ride')+'</h2><p>'+(ride.name?html('rate_for_driver', ride.name):html('ride_finished'))+'</p><div class="rating" aria-label="'+html('rate_ride')+'">'+[1,2,3,4,5].map(n=>'<button data-action="rate" data-id="'+Number(ride.id)+'" data-stars="'+n+'" aria-label="'+html('star_count', n)+'">☆</button>').join('')+'</div><button class="quiet cancel-link" data-action="skip-rating" data-id="'+Number(ride.id)+'">'+html('rate_later')+'</button></section>';}
  async function choosePhoto(){const modal=document.querySelector('#modal');modal.innerHTML='<section class="sheet"><div class="sheet-head"><h2>'+html('phone_photos')+'</h2><button data-action="close-modal" aria-label="'+html('close')+'">×</button></div><div class="gallery-photos"><p>'+html('loading_photos')+'</p></div></section>';try{const result=await nui('Zapp:Action',{action:'gallery',data:{}});if(!modal.querySelector('.gallery-photos'))return;modal.photos=Array.isArray(result.photos)?result.photos:[];modal.querySelector('.gallery-photos').innerHTML=modal.photos.length?modal.photos.map(p=>'<button data-action="gallery-photo" data-id="'+Number(p.id)+'" aria-label="'+html('pick_photo', Number(p.id))+'"><img src="'+esc(imageUrl(p.url))+'" loading="lazy" referrerpolicy="no-referrer" alt="'+html('phone_photo')+'"></button>').join(''):'<p>'+html('no_photos')+'</p>';}catch(e){if(modal.querySelector('.gallery-photos'))modal.querySelector('.gallery-photos').textContent=e.message;}}
  function priceEditor(){const tier=state.categories.find(c=>c.id===(state.driver?.category||category));return '<section class="price-editor"><label for="driver-price">'+html('your_rate')+'</label><div><input id="driver-price" type="text" inputmode="numeric" maxlength="4" value="'+esc(priceDraft??Number(state.profile.rate??tier?.rate??2).toFixed(0))+'" aria-label="'+html('your_rate')+'"><span>'+esc(state.currency)+'/km</span><button class="secondary" data-action="price" '+(pending?'disabled':'')+'>'+html('save')+'</button></div><button class="quiet" data-action="reset-price">'+html('reset_rate')+'</button></section>';}
  function driveView(){
    if(state.active?.role==='driver')return activeRide()+priceEditor();
    const seats = state.categories.find(tier => tier.id === category)?.seats;
    return '<h1>'+html('drive_tab')+'</h1>'+segmented('drive')+priceEditor()+
      '<div class="card"><div class="vehicle-line">'+icon('car')+'<div><strong>'+esc(state.driver?.vehicle||text('your_vehicle'))+'</strong>'+
      (!state.driver?'<small>'+html('driver_seat_help')+'</small>':'')+
      (state.driver?.plate?'<span class="plate">'+esc(state.driver.plate)+'</span>':'')+'</div></div>'+
      '<div class="online '+(state.online?'':'off')+'">'+(state.online?html('you_are_online'):html('you_are_offline'))+'</div>'+
      '<button class="'+(state.online?'secondary':'primary')+'" data-action="online" '+(pending||state.active?'disabled':'')+'>'+(state.online?html('go_offline'):html('go_online'))+'</button></div>'+
      (!state.online && seats > 2 ? '<p class="inline-note">'+html('seats_note', seats)+'</p>' : '')+
      '<h2>'+html('open_requests')+'</h2>'+
      (state.online&&state.requests.length?state.requests.map(r=>'<div class="card"><div class="offer-head"><h3>'+esc(r.passengerName)+'</h3><b>'+money(r.fare)+'</b></div>'+route(r)+'<button class="primary" data-action="accept" data-id="'+Number(r.id)+'" '+(pending?'disabled':'')+'>'+html('accept_ride')+'</button></div>').join(''):
      '<div class="empty"><strong>'+(state.online?html('no_requests'):html('still_offline'))+'</strong>'+(state.online?'<p>'+html('request_notice')+'</p>':'')+'</div>');
  }
  function activityView(){
    return '<h1>'+html('rides')+'</h1>'+(state.history.length?state.history.map(r=>
      '<article class="card"><div class="history-head"><small>'+(r.role==='driver'?html('as_driver'):html('as_passenger'))+' · #'+Number(r.id)+'</small><span class="state '+esc(r.status)+'">'+html('status_' + r.status)+'</span></div>'+
      '<p class="history-date">'+new Date(Number(r.created)*1000).toLocaleString(text('format_locale'),{day:'2-digit',month:'short',hour:'2-digit',minute:'2-digit'})+(r.name?' · '+esc(r.name):'')+'</p>'+route(r)+
      '<div class="fare-row"><span>'+(r.role==='driver'?html('earnings'):html('paid'))+'</span><b>'+money(r.paid)+'</b></div>'+
      (r.rating?'<p class="rated">'+'★'.repeat(Math.min(5,Number(r.rating)))+' <span>'+html('rated')+'</span></p>':r.role==='passenger'&&r.status==='completed'?'<p class="rating-label">'+html('how_was_ride')+'</p><div class="rating" aria-label="'+html('rate_ride')+'">'+[1,2,3,4,5].map(n=>'<button data-action="rate" data-id="'+Number(r.id)+'" data-stars="'+n+'" aria-label="'+html('star_count', n)+'" '+(pending?'disabled':'')+'>☆</button>').join('')+'</div>':'')+tipSummary(r)+'</article>').join(''):
      '<div class="empty"><strong>'+html('no_rides')+'</strong><p>'+html('history_help')+'</p></div>');
  }
  function profileView(){
    const stats=state.stats,profile=state.profile;
    return '<div class="profile-header">'+avatar(profile.name,avatarDraft??profile.avatar)+'<h1>'+esc(profile.name)+'</h1></div>'+
      '<div class="stats"><div><strong>'+Number(stats.trips)+'</strong><small>'+html('rides')+'</small></div><div><strong>'+money(stats.earnings)+'</strong><small>'+html('earnings')+'</small></div><div><strong>'+(stats.ratings?'★ '+Number(stats.rating).toLocaleString(text('format_locale'),{minimumFractionDigits:1,maximumFractionDigits:1}):'–')+'</strong><small>'+html('rating_count', Number(stats.ratings))+'</small></div></div>'+
      '<span class="field-label">'+html('profile_photo')+'</span><button class="secondary gallery-open" data-action="gallery">'+html('profile_photo_pick')+'</button>'+
      '<div class="photo-help"><span>'+html('profile_photo_help')+'</span><button class="quiet" data-action="remove-avatar">'+html('remove_photo')+'</button></div>'+
      '<label class="field-label" for="bio">'+html('about_you')+'</label><textarea id="bio" class="bio" maxlength="160" placeholder="'+html('about_placeholder')+'">'+esc(bioDraft??profile.bio??'')+'</textarea>'+
      '<button class="secondary" data-action="profile" '+(pending?'disabled':'')+'>'+html('save')+'</button>'+
      '<h2>'+html('payment')+'</h2><div class="info-row">'+icon('bank')+html('payment_method')+'<span>'+html('bank')+'</span></div><div class="info-row">'+icon('shield')+html('cancel_after_acceptance')+'<span>'+Number(state.cancellationPercent)+' %</span></div>'+
      '<details class="payment-help"><summary>'+html('cancel_when')+'</summary><p>'+html('cancel_summary', Number(state.cancellationPercent))+'</p><p>'+html('cancel_driver_refund')+'</p></details>';
  }
  function render(){if(!booted||!state)return;const content=document.querySelector('#content'),scroll=content.scrollTop,focus=document.activeElement?.id,selection=document.activeElement?.selectionStart;content.innerHTML=({ride:rideView,drive:driveView,activity:activityView,profile:profileView}[view]||rideView)();content.scrollTop=scroll;document.querySelector('#tabs').innerHTML=[['ride','car',html('ride_tab')],['drive','drive',html('drive_tab')],['activity','activity',html('activity_tab')],['profile','user',html('profile_tab')]].map(([id,symbol,label])=>`<button data-view="${id}" class="${view===id?'active':''}" aria-label="${label}" aria-current="${view===id?'page':'false'}">${icon(symbol)}${label}</button>`).join('');if(focus==='bio'||focus==='driver-price'){const el=document.getElementById(focus);el?.focus({preventScroll:true});if(el&&selection!=null&&el.type!=='url')el.setSelectionRange(selection,selection);}}
  function chooseDestination() {
    const modal = document.querySelector('#modal');
    modal.innerHTML = `<section class="sheet"><div class="sheet-head"><h2>${html('choose_destination')}</h2><button data-action="close-modal" aria-label="${html('close')}">×</button></div><button class="primary gold" data-action="waypoint">${icon('gps')}${html('use_waypoint')}</button>${places.length ? `<input id="place-search" class="search" placeholder="${html('find_place')}" aria-label="${html('find_place')}"><div id="places"></div>` : ''}</section>`;
    renderPlaces('');
  }
  function renderPlaces(search){const modal=document.querySelector('#modal'),list=modal.querySelector('#places');if(!list)return;list.innerHTML=places.map((place,index)=>({place,index})).filter(({place})=>String(place.title||'').toLocaleLowerCase(text('format_locale')).includes(search.toLocaleLowerCase(text('format_locale')))).map(({place,index})=>`<button class="place" data-action="place" data-index="${index}">${icon('pin')}<span><strong>${esc(place.title)}</strong><small>${esc(place.category || text('saved_place'))}</small></span></button>`).join('')||'<p class="fine">'+html('no_places_found')+'</p>';}
  function closeModal(){document.querySelector('#modal').replaceChildren();}
  document.addEventListener('input',event=>{if(event.target.id==='driver-price')priceDraft=event.target.value;if(event.target.id==='bio')bioDraft=event.target.value;if(event.target.id==='place-search')renderPlaces(event.target.value);});
  document.addEventListener('click',async event=>{
    const tab=event.target.closest('[data-view]');if(tab){view=tab.dataset.view;document.querySelector('#content').scrollTop=0;render();return;}
    const button=event.target.closest('[data-action]');if(!button||button.disabled)return;
    const name=button.dataset.action;
    try{
      if(name==='refresh'){await refresh();return;}
      if(name==='places'){chooseDestination();return;}
      if(name==='close-modal'){closeModal();return;}
      if(name==='category'){category=button.dataset.category;selectedDriver=null;if(button.dataset.scope==='ride')await updateQuote();else render();return;}
      if(name==='place'){const place=places[Number(button.dataset.index)];if(place){destination={coords:place.coords,label:place.title};closeModal();await updateQuote();}return;}
      if(name==='waypoint'){const result=await nui('Zapp:Waypoint');destination={coords:result.destination,label:result.label};closeModal();await updateQuote();return;}
      if(name==='select-driver'){selectedDriver=Number(button.dataset.id)||null;await updateQuote();return;}
      if(name==='price'||name==='reset-price'){const rate=Number(String(priceDraft??document.querySelector('#driver-price').value).replace(',','.'));if(name==='price'&&(!Number.isInteger(rate)||rate<(state.minDriverRate??1)||rate>(state.maxDriverRate??1000))){toast(text('rate_invalid'));return;}const result=await action('price',name==='reset-price'?{reset:true}:{rate});if(result){priceDraft=null;render();toast(text('rate_saved'));}return;}
      if(name==='request'){if(!destination){chooseDestination();return;}if(!quote)return;const result=await action('request',{category,driverId:selectedDriver??undefined,destination:destination.coords,destinationLabel:destination.label,maxFare:quote.fare});if(!result)await updateQuote();return;}
      if(name==='online'){await action('online',{online:!state.online,category});return;}
      if(name==='accept'){await action('accept',{id:Number(button.dataset.id)});return;}
      if(name==='call'){const result=await action('call');if(result)toast(text('call_starting'));return;}
      if(name==='navigate'){await nui('Zapp:Navigate',state.active[button.dataset.target]);toast(text('route_set'));return;}
      if(name==='cancel'){const active=state.active;document.querySelector('#modal').innerHTML=`<section class="sheet"><div class="sheet-head"><h2>${html('confirm_cancel')}</h2><button data-action="close-modal" aria-label="${html('close')}">×</button></div><p class="cancel-note">${active.role==='passenger'&&active.status!=='requested'?html('cancel_amount', Number(state.cancellationPercent), money(Math.ceil(active.fare*state.cancellationPercent/100))):html('free_cancel')}</p><button class="danger" data-action="confirm-cancel">${html('cancel_now')}</button><button class="secondary" data-action="close-modal">${html('keep_ride')}</button></section>`;return;}
      if(name==='confirm-cancel'){const result=await action('cancel');if(result)closeModal();return;}
      if(name==='gallery'){await choosePhoto();return;}
      if(name==='gallery-photo'){const photo=document.querySelector('#modal').photos?.find(p=>p.id===Number(button.dataset.id));if(photo){avatarDraft=photo.url;avatarIdDraft=photo.id;closeModal();render();}return;}
      if(name==='remove-avatar'){avatarDraft='';avatarIdDraft=false;render();return;}
      if(name==='profile'){const result=await action('profile',{bio:bioDraft??state.profile.bio,avatarId:avatarIdDraft});if(result){bioDraft=null;avatarDraft=null;avatarIdDraft=undefined;render();toast(text('profile_saved'));}return;}
      if(name==='skip-rating'||name==='open-tip'){promptTip(state.history.find(r=>r.id===Number(button.dataset.id)));return;}
      if(name==='tip'){const amount=Number(button.dataset.amount??document.querySelector('#tip-amount').value);if(!Number.isInteger(amount)||amount<1||amount>(state.maxTip??10000)){toast(text('tip_invalid'));return;}const result=await action('tip',{id:Number(button.dataset.id),amount});if(result){closeModal();toast(result.result===false?html('tip_wait'):html('tip_thanks'));}return;}
      if(name==='rate'){const result=await action('rate',{id:Number(button.dataset.id),stars:Number(button.dataset.stars)});if(result&&document.querySelector('.rating-prompt')){promptTip(state.history.find(r=>r.id===Number(button.dataset.id)));}return;}
      if(['arrive','start','finish'].includes(name)){await action(name);return;}
    }catch(e){toast(e.message);}
  });
  let booting = false;
  async function boot() {
    if (booted || booting) return;
    booting = true;
    try {
      const result = await nui('Core:NuiLoaded');
      messages = result.locale;
      places = Array.isArray(result.places) ? result.places : [];
    } catch {
      const fallback = await fetch('../locales/en.json');
      messages = await fallback.json();
    } finally {
      booting = false;
    }
    booted = true;
    document.documentElement.lang = text('format_locale').split('-')[0];
    document.querySelector('#tabs').setAttribute('aria-label', text('app_nav'));
    document.querySelector('#app').hidden = false;
    document.querySelector('#content').innerHTML = '<div class="loading"><i class="spinner"></i>'+html('loading')+'</div>';
    if (typeof setExternalRouting === 'function') {
      try {
        setExternalRouting(window.name, [{path:'/',index:true},{path:'/drive'},{path:'/activity'},{path:'/profile'}]);
      } catch {}
    }
    await refresh();
  }
  window.LoadRoot=boot;
  window.__externalAppReady=true;
  window.__dispatchAction=(name,payload)=>{if(name==='GetCurrentRoute')return view==='ride'?'/':'/'+view;if(name==='Navigate'){const path=String(payload?.path || '/').split('/').filter(Boolean).pop();view=['drive','activity','profile'].includes(path)?path:'ride';void boot();render();return;}if(name==='Zapp:Refresh')void refresh();return true;};
  window.addEventListener('message',event=>{if(event.data?.action==='Zapp:Refresh')void refresh();});
  window.addEventListener('focus',()=>void refresh());
  setInterval(()=>{if(booted&&!document.hidden)void refresh();},5000);
})();
