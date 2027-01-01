const assert = require('node:assert/strict');
const replies = [];
let click, label, disconnected, direct=0;
let ready, receive, calls=0, switched=false, loading=false, retries=0;
const port={
    onDisconnect:{addListener(fn){disconnected=fn;}},
    onMessage:{addListener(fn){receive=fn;}},
    postMessage(msg){if(msg.state!=='loading') replies.push(msg);}
};
global.chrome={
    action:{onClicked:{addListener(fn){click=fn;}},setTitle(){},setBadgeBackgroundColor(){},setBadgeText({text}){label=text;}},
    runtime:{connectNative(){return port;},onMessage:{addListener(fn){ready=fn;}}},
    tabs:{
        async query(){return [{id:switched?8:7}];},
        async sendMessage(id,msg){
            assert.equal(id,7);
            if(msg.kind==='open-visible'){direct++;return {opened:true};}
            if (!calls++) throw new Error('Document still loading');
            if(msg.kind==='pause-video') return {page:'https://www.youtube.com/watch?v=Left1234567',state:'paused'};
            if(msg.kind==='play-video') {
                assert.equal(msg.id,'Left1234567');
                return {page:'https://www.youtube.com/watch?v=Left1234567',state:'playing'};
            }
            if(loading && ++retries<=11) return {page:'https://www.youtube.com/',video:null};
            if(!loading && calls>3) switched=true;
            return {page:'https://www.youtube.com/',video:'Left1234567'};
        }
    }
};
require('../Bridge/Extension/worker.js');
(async()=>{
    ready({kind:'ready'},{tab:{id:7}});
    await receive({state:'ready'});
    assert.equal(label,'OK');
    disconnected();
    assert.equal(label,'OFF');
    await click({active:true,id:7,incognito:true});
    assert.equal(direct,0);
    await click({active:true,id:7});
    assert.equal(direct,1);
    await receive({nonce:'a'});
    assert.equal(replies[0].video,'Left1234567');
    await receive({nonce:'b',play:'Left1234567',expiry:String(Date.now()/1000+1)});
    assert.equal(replies[1].state,'playing');
    await receive({nonce:'c',play:'Left1234567',expiry:'0'});
    await receive({nonce:'d'});
    assert.equal(replies.length,2);
    switched=false; loading=true;
    await receive({nonce:'e'});
    assert.equal(replies[2].video,'Left1234567');
    assert.equal(retries,12);
    await receive({nonce:'f',pause:'Left1234567',expiry:String(Date.now()/1000+1)});
    assert.equal(replies[3].state,'paused');
    console.log('Worker passed loading, playback, expired message and tab-switch tests.');
})().catch(e=>{console.error(e);process.exitCode=1;});
