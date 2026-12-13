"""Fail before running policy variants when any surveyed country drifts."""
import hashlib
import json
from content_identity import source_bound


def compare_timeline(seed,reference,actual):
    if not reference or len(reference)!=len(actual):
        raise ValueError(f'{seed}: expected {len(reference)} decisions, found {len(actual)}')
    for ref,row in zip(reference,actual):
        expected = {k:str(v) for k,v in ref.items() if k!='trace'}
        if expected!=row:
            diff = {k:(expected.get(k),row.get(k)) for k in sorted(expected.keys()|row.keys())
                    if k not in expected or k not in row or expected[k]!=row[k]}
            raise ValueError(f"{seed} day={ref['day']} slot={ref['slot']} survey vs RULES: {diff}")
    return len(actual)


def check_driver(actual,expected,probe):
    if actual not in (expected,expected+':rv1:'+probe):
        raise ValueError('different experiment control driver or research probe')


def prepare(scan,seeds,report):
    from packet_vectors import trajectory_inputs
    _,proof = trajectory_inputs(scan)
    raw = scan.read_bytes()
    data = json.loads(raw)
    if (hashlib.sha256(raw).hexdigest()!=proof['survey_sha256'] or data['days']!=report['days']+5
            or data['revision']!=report['driver'] or data['seeds']!=seeds or data['build']!=report['native_build']
            or not source_bound(data['revision'],report)):
        raise ValueError('unpaired survey build, seeds or horizon')
    return proof


def verify(scan,proof,seed,actual):
    raw = (scan.parent/str(seed)/'survey.log').read_bytes()
    if (hashlib.sha256(raw).hexdigest()!=proof['logs'][str(seed)]
            or hashlib.sha256(scan.read_bytes()).hexdigest()!=proof['survey_sha256']):
        raise ValueError('changed survey log')
    ref = [json.loads(line[10:]) for line in raw.decode('utf8',errors='replace').splitlines()
           if line.startswith('AI_SURVEY=')]
    return compare_timeline(seed,ref,actual)