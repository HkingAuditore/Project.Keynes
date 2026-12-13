"""Cross over frozen Tiny and Small against RULES without changing intervention thresholds."""
import argparse
import json
from pathlib import Path
from audit import decode
from benchmark import perf_identity
from collect import atomic, digest, revision
from content_identity import live_build
from coverage_audit import pinned
from order_probe import run_block
from train import HoldRelative, DIMS


NETWORKS = ('tiny','small')


def freeze(project,models,report_sha,scan,godot):
    report = json.loads(pinned(models/'report.json',report_sha))
    survey = json.loads(scan.read_bytes())
    seed, = survey['seeds']
    build = live_build(project)
    driver = revision(project,build)
    if (report['build']!=driver or survey['revision']!=driver or survey['build']!=build
            or report['training_only'] is not True or report['release_authorized'] is not False
            or report['calibration'] is not None or type(survey['days']) is not int or survey['days']<15):
        raise ValueError('different or ineligible training panel')
    hashes = {}
    for name in NETWORKS:
        key = name+'_both'
        hashes[name] = report['models'][key]['sha']
        layers,_,margin = decode(pinned(models/(key+'.pkml'),hashes[name]))
        if not isinstance(layers,HoldRelative) or len(layers)!=len(DIMS[name])-1 or margin!=65535:
            raise ValueError('wrong network or intervention threshold')
    return dict(seed=seed,days=survey['days']-5,scan=digest(scan),report=report_sha,
                history=digest(scan.parent/str(seed)/'survey.log'),models=hashes,
                driver=driver,perf_driver=perf_identity(project),godot=digest(godot),
                tools={k:digest(Path(__file__).with_name(k+'.py')) for k in
                       ('panel_order','order_probe','benchmark','packet_audit','audit','train')},
                networks=list(NETWORKS),diagnostic_only=True,release_authorized=False)


def run(godot,project,models,report_sha,scan,out):
    inputs = project,models,report_sha,scan,godot
    plan = freeze(*inputs)
    out.mkdir(parents=True,exist_ok=False)
    atomic(out/'protocol.json',plan)
    results = {}
    reference = None
    for name in NETWORKS:
        def locked():
            if freeze(*inputs)!=plan or json.loads((out/'protocol.json').read_bytes())!=plan:
                raise ValueError('changed panel protocol')
            return dict(**plan,order=['rules',name,name,'rules'],model=plan['models'][name])
        run_block(godot,project,models/(name+'_both.pkml'),scan,out/name,locked,name)
        path = out/name/'order.json'
        result = json.loads(path.read_bytes())
        recording = result['trials'][0]['recording']
        if reference is not None and recording!=reference:
            raise ValueError('different RULES histories across networks')
        reference = recording
        results[name] = dict(sha=digest(path),**{key:result[key] for key in
                             ('forward','reverse','pooled','all_pairs_within_budget')})
    atomic(out/'results.json',dict(**plan,results=results))


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    for key in ('godot','project','models','report_sha','scan','out'):
        cli.add_argument(key,type=str.lower if key=='report_sha' else Path)
    run(**vars(cli.parse_args()))
