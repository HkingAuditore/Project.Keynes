import unittest
import numpy as np
from coverage_extension import choose, rebuild
from test_survey import packet


class PacketSupportTests(unittest.TestCase):
    def setUp(self):
        x=np.array([a[4:] for a in packet(2,0)['actions']],dtype=np.int16)
        self.bounds=np.stack([x.min(0),x.max(0)])

    def test_seed_exclusion_and_conjunction(self):
        # Only the third world can be covered by combining the first two:
        # neither dimension can be discarded just because most others fit.
        data=[packet(2,8,1502),packet(2,0,1503),packet(2,6,1504),packet(3,7,1504)]
        for p,v in zip(data,(0,8,6,7)):
            for row in p['actions']:
                row[5]=v
        result=choose(data,93,self.bounds,6,exchange=True)
        self.assertEqual(result['cross_supported'],2)
        self.assertEqual({r['seed'] for r in result['selected']},{1502,1503})
        self.assertEqual(choose(data[::-1],93,self.bounds,6,exchange=True),result)
        self.assertEqual(choose(data,93,self.bounds,3,exchange=True)['cross_supported'],0)

    def test_unrelated_worlds_do_not_yield_an_empty_plan(self):
        result=choose([packet(2,32767,1502),packet(2,-32768,1503)],92,self.bounds,3,exchange=True)
        self.assertEqual(result['cross_supported'],0)
        self.assertEqual(len(result['selected']),1)

    def test_refuse_invalid_pool(self):
        with self.assertRaisesRegex(ValueError,'unknown coverage strategy'):
            rebuild(None,None,None,dict(strategy='exchange2'))
        left=packet(2,1,1502)
        for bounds in (self.bounds[:,:159],self.bounds[::-1],self.bounds.astype(float),self.bounds.astype(int)+50000):
            with self.assertRaises(ValueError):
                choose([left,packet(2,3,1503)],92,bounds,6,exchange=True)
        for items in ([left],[left,packet(4,2,1503)],[left,packet(2,2,945)],
                      [left,left,packet(2,2,1503)]):
            with self.assertRaises(ValueError):
                choose(items,92,self.bounds,6,exchange=True)