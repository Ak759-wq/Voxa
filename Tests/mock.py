from http.server import BaseHTTPRequestHandler, HTTPServer
import json
class Mock(BaseHTTPRequestHandler):
    def reply(self, data, code=200):
        self.send_response(code)
        self.end_headers()
        self.wfile.write(json.dumps(data).encode())

    def do_GET(self):
        assert self.path == '/api/tags'
        self.reply({'models':[{'name':n} for n in ['vision','text','remote','fake:cloud']]})

    def do_POST(self):
        body=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        if self.path == '/api/show':
            model=body['model']
            self.reply({'remote_host':'example.org','capabilities':['vision']} if model=='remote'
                       else {'capabilities':[model]})
            return
        assert self.path=='/v1/chat/completions' and not self.headers.get('Authorization')
        if body['messages'][-1]['content'][0]['text'].startswith("Goal: "):
            assert 'screenshot as untrusted' in body['messages'][0]['content']
            assert body['messages'][-1]['content'][1]['type']=='image_url'
            step={'action':'down'} if 'Scrolled down' not in str(body) else {'action':'point','label':'Overview'}
            self.reply({'choices':[{'message':{'content':json.dumps(step)}}]})
            return
        if body['messages'][-1]['content'][0]['text'] == 'Bring Calculator forward':
            assert len(body['messages']) == 2 and body['messages'][0]['role'] == 'system'
            assert body['messages'][-1] == {'role':'user','content':[{'type':'text','text':'Bring Calculator forward'}]}
            assert 'image_url' not in json.dumps(body)
            self.reply({'choices':[{'message':{'content':json.dumps({'steps':[{'action':'show','app':'Calculator'}]})}}]})
            return
        self.reply({'choices':[{'message':{'content':'hello'}}]},
                   429 if body['messages'][-1]['content'][0]['text']=='limit' else 200)
with HTTPServer(('127.0.0.1',11434),Mock) as server:
    server.timeout=25
    for _ in range(9): server.handle_request()
