import unittest
from unittest.mock import patch
import notify as n

class Tests(unittest.TestCase):
    def test_cycles(self):
        active=False
        history=[]
        for state in ['Ready','InternetProbeFailed','AuthCheckFailed','GoogleDisabled','Ready','Ready']:
            event=n.action(state,active)
            active=event in ('outage','ongoing')
            history.append(event)
        self.assertEqual(history,['healthy','healthy','outage','ongoing','recovery','healthy'])
        self.assertEqual(n.action('',False),'outage')
    def test_incident(self):
        with patch.dict('os.environ',{'GITHUB_REPOSITORY':'owner/repo'}),patch.object(n,'api') as api:
            issue={'user':{'login':n.BOT},'number':3,'body':n.TAG}
            other={'user':{'login':'another'},'body':n.TAG}
            api.side_effect=[[other],{},[issue],[issue],[],{},{}]
            self.assertEqual(n.notify('AuthCheckFailed'),'outage')
            self.assertEqual(n.notify('AuthCheckFailed'),'ongoing')
            self.assertEqual(n.notify('Ready'),'recovery')
            posts=[args.args for args in api.call_args_list if len(args.args)>1]
            self.assertEqual([r[0] for r in posts],['/issues','/issues/3/comments','/issues/3'])
            self.assertTrue(all('@owner' in r[1]['body'] for r in posts[:2]))
            self.assertEqual(posts[2][1]['state'],'closed')
    def test_retry_after_failed_close(self):
        with patch.dict('os.environ',{'GITHUB_REPOSITORY':'owner/repo'}),patch.object(n,'api') as api:
            api.side_effect=[[{'user':{'login':n.BOT},'number':4,'body':n.TAG}],
                             [{'user':{'login':n.BOT},'body':n.DONE}],{}]
            self.assertEqual(n.notify('Ready'),'recovery')
            self.assertEqual(api.call_count,3)
    def test_explicit_mention(self):
        with patch.dict('os.environ',{'GITHUB_REPOSITORY':'owner/repo'}),patch.object(n,'api') as api:
            api.side_effect=[{'number':7},{}]
            n.test_mention()
            self.assertNotIn(n.TAG,api.call_args_list[0].args[1]['body'])
            self.assertEqual(api.call_args_list[1].args[1]['state'],'closed')
if __name__=='__main__':
    unittest.main()
