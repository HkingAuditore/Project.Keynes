"""Research-specific checks on complete counterfactual groups, not inference inputs."""
import argparse
import json
from pathlib import Path
from collect import atomic
from feature_spec import NAMES
from train import paired_groups
from research_views import compare_views


def measure(group, arms, views=None):
    origin = arms[0][0]
    ref = arms[group.baseline]
    # One queued action adds one item, except MOVE which changes order only.
    # The record is written from the staged view, so it is not evidence of
    # completion. The later committed progress/completion rows supply that.
    before = origin['queued_techs']
    state = group.x[0]
    if sum(int(v) for v in state[71:75]) != before*512:
        raise ValueError('queue length differs from hold observation')
    if state[113] and min(32767,origin['progress']*4096//10000000) != state[79]:
        raise ValueError('initial research progress mismatch')
    result = dict(seed=group.seed,day=group.day,slot=origin['slot'],queued=before,
                  stock_available=bool(state[37]) if state[116] else None,
                  purchased_q12=int(state[35]) if state[116] else None,
                  consumed_q12=int(state[36]) if state[116] else None,
                  observed_head_progress_q12=state[80:84].tolist() if state[117] else None,
                  market_q12={NAMES[i]:int(state[i]) for i in range(38,45)} if state[118] else None,
                  alternatives=[])
    for k,raw in enumerate(arms):
        row = group.x[k]
        count = int(row[137])//512
        if raw[0]['queued_techs'] != before+count-int(row[159]==4096):
            raise ValueError('staged research queue and candidate disagree')
        if group.kinds[k]!=4:
            continue
        operation = {4096:'move',2048:'insert',0:'append'}[int(row[159])]
        if raw[0]['research_share_bp'] != ref[0]['research_share_bp']:
            operation='budget'
        elif count==0 and row[125:129].any():
            operation='weights'
        alt = dict(arm=k,operation=operation,share_bp=raw[0]['research_share_bp'],endpoints=[])
        if views is not None:
            alt['published']=[compare_views(a,b,group.targets[k][1])
                              for a,b in zip(views[group.baseline],views[k])]
        for i,horizon in enumerate((30,90),1):
            report = {'days':horizon}
            for field in ('progress','completed','completed_milestones'):
                a,b,c = origin[field],ref[i][field],raw[i][field]
                if min(a,b,c)<0:
                    report[field]=None
                    continue
                if min(b,c)<a:
                    raise ValueError('cumulative research outcome regressed')
                report[field]=dict(rules=b-a,candidate=c-a,difference=c-b)
            alt['endpoints'].append(report)
        result['alternatives'].append(alt)
    return result


def report(directory):
    # Validate split, observed horizons, exact branch packet and no rejections.
    parts = paired_groups(directory)
    by_key = {}
    for path in directory.glob('*/group.json'):
        raw = json.loads(path.read_text())
        by_key[raw['seed'],raw['day']] = (raw['arms'],raw.get('research_views'))
    return {part:[measure(g,*by_key[g.seed,g.day]) for g in groups] for part,groups in parts.items()}


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('groups',type=Path)
    p.add_argument('out',type=Path)
    args=p.parse_args()
    atomic(args.out,report(args.groups))
