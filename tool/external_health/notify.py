"""No user data, HTTP bodies or credentials in notifications."""
import os
import json
import urllib.request
import urllib.error

def action(state, down):
    if state in ('Ready', 'InternetProbeFailed'):
        return 'recovery' if down else 'healthy'
    return 'ongoing' if down else 'outage'

def api(path, data=None, method=None):
    req = urllib.request.Request(
        'https://api.github.com/repos/' + os.environ['GITHUB_REPOSITORY'] + path,
        data=None if data is None else json.dumps(data).encode(),
        headers={'Authorization': 'Bearer '+os.environ['GH_TOKEN'],
                 'User-Agent':'Seneb-Monitor','Content-Type':'application/json',
                 'Accept':'application/vnd.github+json'}, method=method)
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.load(resp)

TAG='<!-- seneb-monitor-incident-v1 -->'
DONE='<!-- seneb-recovered-v1 -->'
BOT='github-actions[bot]'

def lookup():
    page=1
    while True:
        items=api(f'/issues?state=open&per_page=100&page={page}')
        for item in items:
            if ('pull_request' not in item and item['user']['login']==BOT
                    and (item.get('body') or '').startswith(TAG)):
                return item
        if len(items)<100:
            return None
        page+=1

def notify(state):
    issue=lookup()
    event=action(state, issue is not None)
    owner='@'+os.environ['GITHUB_REPOSITORY'].split('/')[0]
    if event=='outage':
        api('/issues',{'title':'Seneb · تنبيه فحص جاهزية الدخول',
            'body':TAG+'\n'+owner+' تعذّر تأكيد جاهزية الدخول بعد الفحص. راجع سجل المتابعة.'})
    elif event=='recovery':
        path='/issues/'+str(issue['number'])
        # If posting succeeded but closing failed, never duplicate the recovery.
        page=1
        posted=False
        while True:
            comments=api(path+f'/comments?per_page=100&page={page}')
            posted=any(c['user']['login']==BOT and (c.get('body') or '').startswith(DONE) for c in comments)
            if posted or len(comments)<100:
                break
            page+=1
        if not posted:
            api(path+'/comments',{'body':DONE+'\n'+owner+' عادت فحوص جاهزية الدخول في Seneb للنجاح.'})
        api(path,{'state':'closed','state_reason':'completed'},'PATCH')
    return event

def test_mention():
    owner='@'+os.environ['GITHUB_REPOSITORY'].split('/')[0]
    issue=api('/issues',{'title':'اختبار إشعارات Seneb',
                         'body':owner+' تجربة إشعار على الموبايل. لا يوجد بلاغ عطل.'})
    print('Mobile test issue:',issue['number'])
    api('/issues/'+str(issue['number']),{'state':'closed'},'PATCH')

if __name__=='__main__':
    import sys
    if sys.argv[1:]==['--test-mention']:
        test_mention()
        sys.exit(0)
    result=notify(os.getenv('PROBE_STATE',''))
    print('Monitor:',result)
    if result in ('outage','ongoing'):
        print('::warning::Seneb readiness could not be confirmed. Check the active incident.')
