// Inspect rendered links. A direct toolbar click may open a verified video in this tab.
let navigating = false;
document.addEventListener('yt-navigate-start',()=>{navigating=true;});
document.addEventListener('yt-navigate-finish',()=>{navigating=false;});
document.addEventListener('yt-navigate-error',()=>{navigating=false;});
function firstVisibleVideo(open=false) {
    if (navigating) return null;
    if (document.visibilityState !== 'visible') return null;
    const candidates = [];
    for (const link of document.querySelectorAll('a[href*="/watch?"]')) {
        let url;
        try { url = new URL(link.href, location.href); } catch { continue; }
        const id = url.searchParams.get('v');
        if (url.origin !== 'https://www.youtube.com' || url.username || url.password || url.searchParams.getAll('v').length !== 1 || url.pathname !== '/watch' ||
            !/^[a-zA-Z0-9_-]{11}$/.test(id || '') || url.searchParams.has('list')) continue;
        if (link.closest('nav,header,aside,[hidden],ytd-ad-slot-renderer,ytd-promoted-video-renderer,ytd-reel-shelf-renderer,ytd-playlist-renderer,ytd-miniplayer')) continue;
        const r = link.getBoundingClientRect();
        if (r.width < 40 || r.height < 12 || r.bottom <= 0 || r.right <= 0 || r.top >= innerHeight || r.left >= innerWidth) continue;
        const x = (Math.max(0,r.left)+Math.min(innerWidth,r.right))/2;
        const y = (Math.max(0,r.top)+Math.min(innerHeight,r.bottom))/2;
        const hit = document.elementFromPoint(x,y);
        if (!hit || !link.contains(hit)) continue;
        candidates.push({id,top:r.top,left:r.left});
    }
    const top = Math.min(...candidates.map(r=>r.top));
    const first = candidates.filter(r=>r.top <= top+6).sort((a,b)=>a.left-b.left)[0]?.id || null;
    if (open && first && location.origin==='https://www.youtube.com') {
        location.assign('/watch?v='+first);
    }
    return first;
}
function playVerified(id, expiry, pause=false) {
    const url = new URL(location.href);
    if (navigating || Date.now()/1000 >= expiry || document.visibilityState !== 'visible' || !document.hasFocus() ||
        url.origin !== 'https://www.youtube.com' || url.pathname !== '/watch' ||
        url.searchParams.has('list') || url.searchParams.getAll('v').length !== 1 ||
        url.searchParams.get('v') !== id) return null;
    const player = document.querySelector('#movie_player');
    const video = player?.querySelector('video.html5-main-video');
    if (!video || player.classList.contains('ad-showing') || !video.getClientRects().length) return null;
    if (pause) {
        if (!video.paused) video.pause();
        return {page:location.href,state:video.paused?'paused':'pending'};
    }
    if (!video.paused && !video.ended) return {page:location.href,state:'playing'};
    const page = location.href;
    return Promise.race([
        video.play().then(()=>({page,state:video.paused?'pending':'playing'}),
                          e=>({page,state:e.name==='NotAllowedError'?'blocked':'pending'})),
        new Promise(resolve=>setTimeout(()=>resolve({page,state:'pending'}),500))
    ]);
}
chrome.runtime.onMessage.addListener((msg,_,respond)=>{
    if (msg.kind === 'open-visible') {
        respond({opened:!!firstVisibleVideo(true)});
        return;
    }
    if (msg.kind === 'play-video' || msg.kind === 'pause-video') {
        Promise.resolve(playVerified(msg.id,msg.expiry,msg.kind==='pause-video')).then(respond,()=>respond(null));
        return true;
    }
    if (msg.kind === 'visible-video') respond({page:location.href,video:firstVisibleVideo()});
});
function notify() {
    if (document.visibilityState === 'visible' && chrome.runtime?.id)
        chrome.runtime.sendMessage({kind:'ready'}).catch(()=>{});
}
document.addEventListener('visibilitychange',notify);
window.addEventListener('focus',notify);
notify();
window.addEventListener('pageshow',notify);
document.addEventListener('yt-navigate-finish',notify);