"""Reproduce country_ai_policy.inc scoring from the compiled headless catalog."""
import json

AGENDA = ['develop','expand','accumulate','era_push','stabilize']


def preferences(text):
    lines = [s.removeprefix('AI_PREFERENCES=') for s in text.splitlines()
             if s.startswith('AI_PREFERENCES=')]
    if len(lines)!=1:
        raise ValueError('expected one native AI preference catalog')
    data = json.loads(lines[0])
    table = data.get('personalities')
    if (data.get('agendas')!=AGENDA or not isinstance(table,dict) or not table
            or any(not key or not isinstance(bias,list) or len(bias)!=5
                   or any(type(v)!=int or not -2**31<=v<2**31 for v in bias)
                   for key,bias in table.items())):
        raise ValueError('invalid preference catalog')
    return table


def weights(table, personality, agenda):
    if personality not in table or agenda not in AGENDA:
        raise ValueError('unknown AI personality or agenda')
    bias = table[personality]
    return [w*min(100000,max(1,bias[i]))*(12 if AGENDA[i]==agenda else 10)
            for w,i in zip((25,20,15,15,15,10),(4,4,2,0,3,1))]


def trunc(n, d):
    return n//d if n>=0 else -((-n)//d)


def policy_score(values, w):
    if len(values)!=32 or any(not -32768<=v<=32767 for v in values):
        raise ValueError('invalid model outputs')
    total = 0
    for offset,time in ((0,4),(16,6)):
        v = list(map(int,values[offset:offset+16]))
        groups = (trunc(v[0]-v[1],2),trunc(v[2]+v[3],2),trunc(v[4]+v[5],2),
                  trunc(sum(v[8:11]),3),trunc(sum(v[11:14]),3),trunc(v[14]+v[15],2))
        total += time*sum(a*b for a,b in zip(w,groups))
    return trunc(total,10*sum(w))
