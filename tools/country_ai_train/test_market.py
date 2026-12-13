import unittest
import tempfile
from pathlib import Path
import json
from market import report
from market import windows
from test_completion import timeline
from survey import packets


class MarketTests(unittest.TestCase):
    def test_market_lead_does_not_borrow_other_country_or_fill_missing(self):
        rows=timeline()
        for r in rows[3:]:
            header,*actions=r['trace'].split(';')
            updated=[]
            for action in actions:
                a=list(map(int,action.split()))
                if r['day']!=12:
                    a[4+118]=4096
                    a[4+43]=512
                    a[4+40]=70
                    if r['day'] in (3,17):
                        a[4+41]=35
                        a[4+44]=2048
                updated.append(' '.join(map(str,a)))
            r['trace']=';'.join([header,*updated])
        scan=packets(940,92,rows)
        first=windows(940,92,rows,scan,30)[0]
        self.assertEqual(first['day'],2)
        self.assertEqual(first['supply'],'no_signal')
        self.assertEqual(first['completed'],1)
        self.assertIsNone(first['first_delivery_days'])
        self.assertEqual(windows(940,92,rows,scan,30)[1]['supply'],'delivery')
        self.assertEqual(windows(940,92,rows,scan,90)[0]['first_completion_days'],30)
        for args in [(940,92,rows,scan,20),(940,92,rows,scan[:-1],30),(945,92,rows,scan,90)]:
            with self.assertRaises(ValueError):
                windows(*args)

    def test_report_requires_exact_training_logs(self):
        rows=timeline()
        data=dict(seeds=[940],days=92,packets=packets(940,92,rows))
        with tempfile.TemporaryDirectory() as tmp:
            scan=Path(tmp)/'survey.json'
            log=Path(tmp)/'940'/'survey.log'
            log.parent.mkdir()
            text=''.join('AI_SURVEY='+json.dumps(r)+'\n' for r in rows)+'1 check, 0 failures\n'
            log.write_text(text)
            scan.write_text(json.dumps(data))
            self.assertFalse(report(scan)['release_authorized'])
            for bad in (dict(data,seeds=[940,940]),dict(data,seeds=[940,941]),
                        dict(data,packets=data['packets'][::-1]),dict(data,days=5)):
                scan.write_text(json.dumps(bad))
                with self.assertRaises(ValueError):
                    report(scan)
            scan.write_text(json.dumps(data))
            log.write_text(text+'SCRIPT ERROR: stopped')
            with self.assertRaises(ValueError):
                report(scan)

    def test_first_observed_delivery_and_negative_progress(self):
        rows=timeline()
        scan=packets(940,92,rows)
        self.assertEqual(windows(940,92,rows,scan,30)[0]['supply'],'missing')
        rows[3]['completed']=1
        with self.assertRaises(ValueError):
            windows(940,92,rows,scan,30)