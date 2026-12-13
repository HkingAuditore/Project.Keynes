"""Validation shared by cold replay and integrated research recording."""
def check_view(view, day, handle):
    offsets, queue = view['queue_offsets'], view['queue_technology_indices']
    states, progress = view['technology_states'], view['technology_progress']
    weights = view['domain_weights_bp']
    if (view['day']!=day or view['handle']!=handle or len(offsets)!=5 or offsets[0]!=0
            or offsets[-1]!=len(queue) or len(queue)!=len(set(queue))
            or any(not 0<=b-a<=8 for a,b in zip(offsets,offsets[1:]))
            or len(weights)!=4 or min(weights)<0 or sum(weights)!=10000
            or not states or len(states)!=len(progress) or min(progress)<0
            or any(s not in range(6) for s in states)
            or any(t not in range(len(states)) or states[t]!=3 for t in queue)
            or any(view[k]<0 for k in ('technology_points_stock','purchased_total','consumed_total',
                                       'progress_total','completed_total'))):
        raise ValueError('invalid research publication')
    return [queue[a] if b>a else -1 for a,b in zip(offsets,offsets[1:])]


def check_series(views, day, handle, target, operation):
    if len(views)!=3:
        raise ValueError('missing publication')
    previous=None
    for v,d in zip(views,(day,day+30,day+90)):
        heads=check_view(v,d,handle)
        if 'heads' in v and heads!=v['heads']:
            raise ValueError('inconsistent queue heads')
        v['heads']=heads
        if previous and (len(v['technology_states'])!=len(previous['technology_states']) or
                         any(v[k]<previous[k] for k in ('purchased_total','consumed_total',
                                                       'progress_total','completed_total'))):
            raise ValueError('invalid research history')
        previous=v
    if target < -1 or target >= len(views[0]['technology_states']):
        raise ValueError('target outside published catalog')
    if operation and (target<0 or (target not in views[0]['heads'] and views[0]['technology_states'][target]<4)):
        raise ValueError('selected research did not take priority')
    return views


def compare_views(a,b,target):
    # Progress can roll over on completion. Preserve the two raw values and
    # completion states instead of treating a completed node as lost progress.
    if (a['day']!=b['day'] or a['handle']!=b['handle'] or
            len(a['technology_states'])!=len(b['technology_states']) or
            not -1<=target<len(a['technology_states'])):
        raise ValueError('unmatched research views')
    return dict(day=b['day'],target=target,changed_heads=a['heads']!=b['heads'],
                progress_total_delta=b['progress_total']-a['progress_total'],
                changed_progress=sum(i!=j for i,j in zip(a['technology_progress'],b['technology_progress'])),
                changed_states=sum(i!=j for i,j in zip(a['technology_states'],b['technology_states'])),
                target_progress=[v['technology_progress'][target] for v in (a,b)] if target>=0 else None,
                target_states=[v['technology_states'][target] for v in (a,b)] if target>=0 else None)
