// A corps is an organization, not an army spawn. Quotas never mint personnel.
bool test_corps(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 932), "corps fixture");
    MilitaryCommand create;
    create.ints = {0, 60, 1, 20}; create.longs = {0x6a21, 0x677f}; create.count = 1;
    ST_CHECK(sim.submit(MCMD_CORPS_TEMPLATE, 0, create), "save quota template");
    ST_STEP(sim, sim.day + 1);
    auto &rows = sim.core._corps;
    ST_CHECK(rows.size() == 1 && rows[0].is_template, "template committed");
    MilitaryCommand copy;
    copy.other = rows[0].id; copy.count = 2; copy.longs = {0x7532};
    ST_CHECK(!sim.submit(MCMD_CORPS_CREATE, 1, copy), "foreign template rejected");
    ST_CHECK(sim.submit(MCMD_CORPS_CREATE, 0, copy), "create from template without cell");
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(rows.size() == 2 && rows[1].quotas == create.ints && rows[1].priority == 2 &&
        rows[1].armies.empty() && rows[1].name[0] == 0x7532, "copy is independent and starts empty");
    create.other = rows[0].id;
    create.ints = {0, 40, 0, 50};
    ST_CHECK(!sim.submit(MCMD_CORPS_EDIT, 0, create), "duplicate unit rejected");
    create.ints = {0, 30};
    ST_CHECK(sim.submit(MCMD_CORPS_EDIT, 0, create), "edit template");
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(rows[1].quotas[1] == 60 && rows[0].quotas[1] == 30, "editing template cannot change corps");
    auto bytes = sim.core.encode();
    MilitaryCore restored;
    std::string error;
    ST_CHECK(restored.configure(make_catalog(), 932, error) && restored.set_terrain(t, error) &&
        restored.restore(bytes.data(), bytes.size(), error) && restored.encode() == bytes &&
        restored.state_hash() == sim.core.state_hash(), "corps identity, name and quotas round trip");
    MilitaryCommand remove;
    remove.other = rows.back().id;
    ST_CHECK(sim.submit(MCMD_CORPS_REMOVE, 0, remove) && sim.submit(MCMD_CORPS_CREATE, 0, {}), "replace corps");
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(rows.size() == 2 && rows.back().id > remove.other && rows.back().quotas.empty(), "IDs never reused");
    return true;
}
