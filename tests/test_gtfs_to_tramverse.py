"""Synthetic feed only. Package documents are checked by the repository validator."""
import json
import subprocess
import sys
import zipfile
from pathlib import Path

import pytest

TOOLS = Path(__file__).resolve().parents[1] / "tools"
sys.path.insert(0,str(TOOLS))
import gtfs_to_tramverse as gtfs
from tramverse.contracts import schema_findings


def fixture(folder, operator):
    files = {
        "agency": "agency_id,agency_name,agency_timezone\na,"+operator+",Europe/Berlin\nb,Andere,Europe/Berlin",
        "routes": "route_id,agency_id,route_type,route_short_name\n01,a,900,1\n02,a,700,2\n03,b,0,3\n04,a,0,N1",
        "trips": "trip_id,route_id,service_id,block_id\na,01,w,7\nb,04,w,7\nc,02,w,7\nd,03,w,7",
        "stops": "stop_id,stop_name,stop_lat,stop_lon,platform_code\ns,Start,52,13,A\nt,Ziel,52.001,13,B",
        "stop_times": "trip_id,stop_id,stop_sequence,arrival_time,departure_time\n"
          "b,t,1,25:10:00,25:10:00\na,t,2,25:00:00,25:00:00\nb,s,2,25:20:00,25:20:00\na,s,1,23:59:00,23:59:00",
        "calendar_dates": "service_id,date,exception_type\nw,20261225,1",
    }
    for k,v in files.items():
        (folder/(k+".txt")).write_text(v+"\n", encoding="utf-8-sig")


def run(folder, *args, success=True):
    result=subprocess.run([sys.executable,str(TOOLS/"gtfs_to_tramverse.py"),*args],
        cwd=folder,capture_output=True,encoding="utf-8",errors="replace")
    assert result.returncode==(0 if success else 2),result.stderr
    return result.stdout


@pytest.mark.parametrize("city,operator",[
    ("erfurt","Erfurter Verkehrsbetriebe AG (EVAG)"),
    ("potsdam","Verkehrsbetrieb Potsdam GmbH"),
    ("brandenburg","Verkehrsbetriebe Brandenburg an der Havel GmbH"),
    ("cottbus","Cottbusverkehr GmbH"),
    ("frankfurt-oder","Stadtverkehrsgesellschaft mbH Frankfurt (Oder)")])
def test_city(tmp_path,city,operator):
    fixture(tmp_path,operator)
    with zipfile.ZipFile(tmp_path/"data.zip","w") as archive:
        for path in tmp_path.glob("*.txt"):
            archive.write(path,"sub/"+path.name)
    report=run(tmp_path,"data.zip","--city",city)
    data=json.loads(next(tmp_path.glob("*-timetable.json")).read_bytes())
    assert "2 offen" in report
    assert data["metadata"]["license"] is None
    assert set(data["routes"])=={"01","04"}
    assert data["services"]["w"]["added"]==["2026-12-25"]
    assert data["courses"][0]["turns"]==[{"at":"t","seconds":600}]
    assert data["trips"][0]["calls"][1]==[90000,90000]
    assert data["stops"]["t"]["track_node_id"] is None
    run(tmp_path,"data.zip","--city",city,success=False)


def test_platforms():
    stop=dict(stop_lat=52,stop_lon=13)
    nodes=[dict(track_node_id=i,_pos=(52,13),platform_code=i) for i in ["A","B"]]
    assert gtfs.match_stop("s",stop,nodes,35)["status"]=="ambiguous"
    stop["platform_code"]="B"
    assert gtfs.match_stop("s",stop,nodes,35)["track_node_id"]=="B"
    nodes[1]["_pos"]=(52.0004,13)
    assert gtfs.match_stop("s",stop,nodes,35)["track_node_id"] is None
    assert "over_35m" in gtfs.match_stop("s",stop,nodes,50)["warnings"]
    assert gtfs.match_stop("s",{},nodes,35)["status"]=="missing_stop"
    with pytest.raises(ValueError):
        gtfs.seconds("01:60:00")


def test_package(tmp_path):
    fixture(tmp_path,"Example")
    (tmp_path/"provenance").mkdir()
    def write(name,obj):
        (tmp_path/name).write_text(json.dumps(obj))
    write("days.json",{"2026-12-25":["holiday","vacation"]})
    graph=dict(package_id="example-current",vehicle_ids=["vh-test"],depots={"s":"Depot"},
        stops=[dict(lat=52+i*.001,lon=13,track_node_id="nd-"+s,platform_id="pf-"+s)
               for i,s in enumerate("st")],
        paths=[dict(route_id=r,platform_ids=["pf-"+x for x in pair],
               route=[dict(segment_id="sg-main",travel=way)])
               for r,pair,way in [("01","st","forward"),("04","ts","backward")]])
    track=dict(package_id="example-current",nodes=[dict(id="nd-"+s) for s in "st"],
        segments=[dict(id="sg-main",from_node="nd-s",to_node="nd-t",status="in_service",
                       direction="both",alignment=[dict(length_m=120)])],
        platforms=[dict(id="pf-"+s,stop_id="hs-"+s,travel="both",stop_point=dict(segment_id="sg-main",at_m=at))
                   for s,at in [("s",10),("t",100)]])
    write("stops.json",graph)
    write("track.json",track)
    (tmp_path/"feed_info.txt").write_text("feed_publisher_name,feed_publisher_url\nTest,https://example.org\n")
    args=[".","--custom-agency","Example","--package-id","example-current","--days","days.json",
          "--stops","stops.json","--track","track.json","--package-dir",".","--license","CC-BY-4.0",
          "--retrieved-on","2026-12-25"]
    run(tmp_path,*args)
    for name in ["timetable.json","provenance/gtfs.json"]:
        assert not schema_findings(json.loads((tmp_path/name).read_bytes()), name)
    data=json.loads((tmp_path/"example-current-timetable.json").read_bytes())
    assert data["services"]["w"]["groups"]["vacation"]==["2026-12-25"]
    assert len(data["courses"][0]["depot_trips"])==2
    original=(tmp_path/"example-current-timetable.json").read_bytes()
    graph["paths"]=[]
    write("stops.json",graph)
    run(tmp_path,*args,"--force",success=False)
    assert (tmp_path/"example-current-timetable.json").read_bytes()==original


def test_repeated_traversal():
    segment=dict(from_node="n",to_node="n",direction="both",status="in_service",alignment=[dict(length_m=100)])
    platforms={s:dict(travel="both",stop_point=dict(segment_id="sg-loop",at_m=m))
               for s,m in [("a",80),("b",20)]}
    route=[dict(segment_id="sg-loop",travel="forward")]
    with pytest.raises(ValueError):
        gtfs.check_path(route,["a","b"],platforms,{"sg-loop":segment})
    gtfs.check_path(route*2,["a","b"],platforms,{"sg-loop":segment})


def test_regular_days_missing_times_and_split_blocks(tmp_path):
    fixture(tmp_path,"VBBr")
    (tmp_path/"calendar.txt").write_text("service_id,"+",".join(gtfs.DAYS)+",start_date,end_date\nw,1,1,1,1,1,0,0,20261224,20261227\n")
    (tmp_path/"calendar_dates.txt").write_text("service_id,date,exception_type\nw,20261225,2\nw,20261226,1\n")
    path=tmp_path/"stop_times.txt"
    path.write_text(path.read_text(encoding="utf-8-sig").replace("25:10:00,25:10:00",",25:10:00"))
    run(tmp_path,".","--city","brandenburg")
    data=json.loads((tmp_path/"brandenburg-havel-current-timetable.json").read_bytes())
    assert data["services"]["w"]["groups"]=={"weekday":["2026-12-24"],"saturday":["2026-12-26"]}
    assert data["incomplete_trips"][0]["calls"][0][0] is None
    assert data["courses"][0]["trip_ids"]==["a"]


def test_mobile_export(tmp_path):
    fixture(tmp_path, "EVAG")
    times = tmp_path/"stop_times.txt"
    times.write_text("trip_id,stop_id,stop_sequence,arrival_time,departure_time,pickup_type,stop_headsign,timepoint\n"
                     "a,s,1,23:59:00,23:59:00,1,,1\na,t,2,25:00:00,25:00:00,0,,1\n"
                     "b,t,1,25:10:00,25:10:00,2,</script>,0\nb,s,2,25:20:00,25:20:00,0,,1\n",
                     encoding="utf-8")
    run(tmp_path, ".", "--city", "erfurt", "--mobile")
    page = (tmp_path/"erfurt-current-timetable.html").read_text(encoding="utf-8")
    index = json.loads(page.split("const data=", 1)[1].split(";\n", 1)[0])
    assert index["names"] == ["Ziel"]
    assert index["dates"] == [["2026-12-25"]]
    assert index["destinations"] == [["N1", "</script>", "B", "2"]]
    assert r"\u003c/script>" in page
    assert 'id="s0">[[90600,0,0,1]]</script>' in page
    assert not (tmp_path/"erfurt-current-timetable.json").stat().st_size == 0
