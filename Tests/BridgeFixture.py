"""Offline Linux fixture. Requires Swift, Chromium and Playwright. No extension install."""
import json, pathlib, struct, subprocess, tempfile, uuid, time
from playwright.sync_api import sync_playwright
from pathlib import Path
root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as d, sync_playwright() as p:
    host = Path(d)/"LinkReader"
    subprocess.run(["swiftc","-use-ld=bfd","-module-cache-path",d+"/cache",str(root/"Bridge/Host.swift"),"-o",str(host)],check=True)
    manifest=json.loads(subprocess.check_output([str(host),"--manifest",(root/"Bridge/id").read_text().strip(),str(host)]))
    assert manifest["path"]==str(host) and manifest["name"]=="local.voxa.links"
    browser = p.chromium.launch(executable_path='/usr/bin/chromium',headless=True)
    page = browser.new_page()
    page.route('**/*',lambda r:r.fulfill(content_type='text/html',body="""<style>a{display:block;width:250px;height:80px}</style>
    <nav><a href="/watch?v=Navigation1">Nav</a></nav>
    <a style="display:none" href="/watch?v=Hidden12345">Hidden</a>
    <a href="/watch?v=Playlist123&list=x">Playlist</a>
    <a style="position:absolute;left:500px;top:180px" href="/watch?v=Right123456">Right</a>
    <a style="position:absolute;left:40px;top:180px" href="/watch?v=Left1234567">Left</a>"""))
    page.goto('https://www.youtube.com/results?search_query=fixture')
    code=(root/'Bridge/Extension/links.js').read_text().split('chrome.runtime.onMessage')[0]
    js='()=>{'+code+';return firstVisibleVideo()}'
    child=subprocess.Popen([str(host),d],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
    try:
        size=struct.unpack('<I',child.stdout.read(4))[0]
        assert json.loads(child.stdout.read(size))==dict(state='ready')
        for value in ['Left1234567','Right123456',None]:
            nonce=str(uuid.uuid4())
            Path(d,'request').write_text(nonce)
            n=struct.unpack('<I',child.stdout.read(4))[0]
            assert json.loads(child.stdout.read(n))==dict(nonce=nonce)
            visible=page.evaluate(js)
            assert visible==value,visible
            msg=dict(nonce=nonce,page=page.url,video=visible or "")
            payload=json.dumps(msg).encode()
            child.stdin.write(struct.pack('<I',len(payload))+payload)
            child.stdin.flush()
            for _ in range(40):
                if Path(d,'response').exists() and json.loads(Path(d,'response').read_text())==msg: break
                time.sleep(.01)
            else: raise AssertionError('Missing response')
            if value:page.locator('a[href$="'+value+'"]').evaluate('(e)=>e.remove()')
        page.goto('https://www.youtube.com/results?search_query=fixture')
        with page.expect_navigation():
            page.evaluate('()=>{'+code+';firstVisibleVideo(true)}')
        assert page.url=='https://www.youtube.com/watch?v=Left1234567'
        print("Direct action opened the first eligible video URL in the same tab.")
        page.bring_to_front()
        page.evaluate("""()=>{document.body.innerHTML='<div id="movie_player"><video class="html5-main-video"></video></div>';
            const v=document.querySelector('video'); window.calls=0;
            Object.defineProperty(v,'paused',{get:()=>window.calls===0});
            v.play=async()=>{window.calls++};}""")
        check='id=>{'+code+';return playVerified(id,Date.now()/1000+2)}'
        assert page.evaluate(check,'Right123456') is None
        assert page.evaluate(check,'Left1234567')['state']=='playing'
        assert page.evaluate(check,'Left1234567')['state']=='playing'
        assert page.evaluate('window.calls')==1
        page.evaluate("()=>{document.querySelector('video').pause=()=>{window.calls=0}}")
        pause='id=>{'+code+';return playVerified(id,Date.now()/1000+2,true)}'
        assert page.evaluate(pause,'Right123456') is None
        assert page.evaluate('window.calls')==1
        assert page.evaluate(pause,'Left1234567')['state']=='paused'
        assert page.evaluate(pause,'Left1234567')['state']=='paused'
        assert page.evaluate('window.calls')==0
        print('Pause checked on mock player, wrong video and repeated pause.')
        page.evaluate("""()=>{window.calls=0;document.querySelector('video').play=async()=>{throw new DOMException('blocked','NotAllowedError')}}""")
        assert page.evaluate(check,'Left1234567')['state']=='blocked'
        nonce=str(uuid.uuid4())
        Path(d,'request').write_text(nonce+'|Left1234567|'+str(time.time()+2))
        n=struct.unpack('<I',child.stdout.read(4))[0]
        message=json.loads(child.stdout.read(n))
        assert message['nonce']==nonce and message['play']=='Left1234567'
        nonce=str(uuid.uuid4())
        Path(d,'request').write_text(nonce+'|pause|Left1234567|'+str(time.time()+2))
        n=struct.unpack('<I',child.stdout.read(4))[0]
        message=json.loads(child.stdout.read(n))
        assert message['nonce']==nonce and message['pause']=='Left1234567' and 'play' not in message
        print('Mock player start, no double play, changed video, blocked playback and native play request passed.')
        print("Offline Chromium layout and Swift native messaging framing passed, including no visible video.")
    finally:
        child.stdin.close()
        child.wait(timeout=3)
        browser.close()
