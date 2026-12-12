"""Offline tests. Synthetic reads verify the parser only and never create board logs."""
import contextlib
import io
import json
from pathlib import Path
import unittest
import host

class Fixture:
    def __init__(self):
        self.writes=[]
        self.reads=[]
    def w(self,a,v):
        if self.writes.pop(0)!=(a,v):raise AssertionError((a,v))
    def r(self,a):
        addr,value=self.reads.pop(0)
        if addr!=a:raise AssertionError((addr,a))
        return value

class TestLegacy(unittest.TestCase):
    def test_matrix(self):
        reference=host.load(host.REF/'expected.json')['words']
        digests=host.load(host.REF/'expected_strict.json')['pairs']
        covered=set()
        for key,count in host.COUNTS.items():
            if key.startswith('fx'):continue
            link=Fixture()
            async_mode=key.startswith('ft')
            if async_mode:link.reads.append((0x180,0x53545231))
            for i in range(count//2):
                idx=host.pair_id(key,i)
                self.assertEqual(bool(idx&8),async_mode)
                self.assertEqual(bool(idx&1),key!='ft3' and (key!='fs3' or i%2==1 and i<8))
                self.assertNotIn(idx,covered)
                covered.add(idx)
                link.reads.append((4*i,int(reference[idx],16)))
                if async_mode:
                    _,s0,s1=digests[str(idx)]
                    link.reads.extend([(0x80+4*i,int(s0,16)),(0x100+4*i,int(s1,16))])
            before=link.reads.copy()
            rows=host.matrix(link,key)
            self.assertTrue(all(r['pass'] for r in rows))
            self.assertFalse(link.reads)
            self.assertEqual(len(rows),count)
            addr,value=before[-1]
            link.reads=before[:-1]+[(addr,value^1)]
            self.assertEqual(sum(not r['pass'] for r in host.matrix(link,key)),2)
        self.assertEqual(covered,set(range(112)))

    def test_fx(self):
        for key in ['fx1','fx2']:
            link=Fixture()
            for case in host.vectors(key):
                link.writes.append((0,case['slot']))
                link.writes.extend(map(tuple,case['commands']))
                expected=[case['slot'],case['steps'],case['checked'],*case['hashes']]
                link.reads.extend(zip([0,4,8,*range(128,164,4)],expected))
            before=link.reads.copy(),link.writes.copy()
            with contextlib.redirect_stdout(io.StringIO()):rows=host.replay(link,key)
            self.assertTrue(all(r['pass'] for r in rows))
            self.assertFalse(link.reads or link.writes)
            self.assertEqual(len(rows),host.COUNTS[key])
            link.reads,link.writes=before
            addr,value=link.reads[-1]
            link.reads[-1]=(addr,value^1)
            with contextlib.redirect_stdout(io.StringIO()):bad=host.replay(link,key)
            self.assertEqual(sum(not r['pass'] for r in bad),1)
if __name__=='__main__':unittest.main()
