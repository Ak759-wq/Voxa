let host, connected=false;
function badge(text,detail) {
    chrome.action.setBadgeText({text});
    chrome.action.setBadgeBackgroundColor({color:text==='OK'?'#147454':'#A74222'});
    chrome.action.setTitle({title:detail+' · Click to open the first visible YouTube video'});
}
// Toolbar path is independent of native messaging. Only the content script in
// the active YouTube tab can act, and it validates the rendered destination.
chrome.action.onClicked.addListener(async tab=>{
    if (!tab?.active || tab.incognito) return;
    attach();
    const result = await chrome.tabs.sendMessage(tab.id,{kind:'open-visible'}).catch(()=>null);
    if (!result?.opened) badge('?',result?'No visible regular video':'Refresh a YouTube tab');
});
function attach() {
    if (host) return;
    const port = chrome.runtime.connectNative('local.voxa.links');
    host = port;
    port.onDisconnect.addListener(()=>{
        const problem = chrome.runtime.lastError?.message || 'Mac helper disconnected';
        if (host===port) { host=null; connected=false; badge('OFF',problem); }
    });
    port.onMessage.addListener(async ({nonce,play,pause,expiry,state})=>{
        if (pause && play) return;
        const videoID = pause || play;
        if (state==='ready') { connected=true; badge('OK','Voxa Mac helper connected'); return; }
        if (!nonce) return;
        try {
            const [tab] = await chrome.tabs.query({active:true,lastFocusedWindow:true});
            if (!tab || tab.incognito) return;
            if (videoID && (!/^[A-Za-z0-9_-]{11}$/.test(videoID) || !Number.isFinite(Number(expiry)))) return;
            // A real reader can still be waiting on YouTube's first render.
            // Acknowledge before polling so a disconnected reader doesn't cost a full load timeout.
            if (!videoID) port.postMessage({nonce,state:'loading'});
            for (let i=0;i<(videoID?14:22);i++) {
                if (videoID && Date.now()/1000 >= Number(expiry)) return;
                if (i>0) {
                    const [stillActive] = await chrome.tabs.query({active:true,lastFocusedWindow:true});
                    if (stillActive?.id !== tab.id) return;
                }
                const message = videoID ? {kind:pause?'pause-video':'play-video',id:videoID,expiry:Number(expiry)} : {kind:'visible-video'};
                const result = await chrome.tabs.sendMessage(tab.id,message).catch(()=>null);
                if (result?.state || result?.video || (!videoID && i===21)) {
                    const [current] = await chrome.tabs.query({active:true,lastFocusedWindow:true});
                    if (current?.id === tab.id && result?.page)
                        port.postMessage({nonce,page:result.page,video:result.video || '',state:result.state || ''});
                    return;
                }
                await new Promise(resolve=>setTimeout(resolve,100));
            }
        } catch { /* Tab closed or no YouTube content script. */ }
    });
}
chrome.runtime.onMessage.addListener((msg,sender)=>{
    if (msg.kind==='ready' && sender.tab && !sender.tab.incognito) {
        attach();
        if (connected) badge('OK','Voxa Mac helper connected');
    }
});
