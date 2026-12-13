// Portable golden-vector runner. Build this same translation unit for all targets.
#include "../../gdext/src/country_ai_model.h"
#include <fstream>
#include <iostream>
#include <iterator>
#include <chrono>

struct Row {
    pk::CountryAiFeatureVector x;
    pk::CountryAiPrediction y;
};

// Adjacent arms with equal state may share computation, never final scores.
static bool matches(const pk::CountryAiModel &model, Row *rows, size_t n) {
    model.infer_packet(rows,n);
    for (size_t i=0;i<n;++i) if (rows[i].y!=model.infer(rows[i].x)) return false;
    return true;
}

// Exercise empty, singleton and full-width spans on every layer. The input
// bytes have passed load(); synthetic rows are verification only, never labels.
static bool edge_weights(std::vector<uint8_t> bytes) {
    const auto read=[&](size_t i) { return unsigned(bytes[i])+256u*bytes[i+1]; };
    size_t pos=660;
    for (unsigned layer=0;layer<read(12);++layer) {
        const unsigned n=read(pos), m=read(pos+4);
        bytes[pos+8]=7;
        pos+=12;
        const size_t biases=pos;
        pos+=4*m;
        for (unsigned j=0;j<m;++j) {
            const uint32_t bias=j%8==6 ? 0x80000000u : j%8==7 ? 0x7fffffffu : 192u;
            for (unsigned i=0;i<4;++i) bytes[biases+4*j+i]=uint8_t(bias>>(8*i));
            for (unsigned i=0;i<n;++i) {
                const unsigned first=layer ? 0 : 120;
                const bool active=j%8==1 ? i==first : j%8==2 ? i==n-1 :
                    j%8==3 ? i==first || i==n-1 : j%8==4 ? i==first+1 :
                    j%8==5 ? i+1==n/2 : j%8>=6;
                bytes[pos++]=active ? (j%2 ? 127 : 128) : 0;
            }
        }
    }
    if (pos+8!=bytes.size()) return false;
    uint64_t hash=14695981039346656037ull;
    for (size_t i=0;i<pos;++i) hash=(hash^bytes[i])*1099511628211ull;
    for (unsigned i=0;i<8;++i) bytes[pos+i]=uint8_t(hash>>(8*i));
    pk::CountryAiModel model;
    if (!model.load(bytes.data(),bytes.size())) return false;
    std::array<Row,16> rows{};
    for (size_t k=0;k<rows.size();++k) {
        rows[k].x.fill(INT16_MAX);
        for (unsigned i=120;i<160;++i) rows[k].x[i]=k%2 ? INT16_MIN : int16_t(i*k);
    }
    if (!matches(model,rows.data(),rows.size())) return false;
    if (bytes[4]==4) {
        if (model.predict_packet(rows.data(),rows.size())) return false;
        for (auto &r:rows) r.x[119]=0;
    }
    if (bytes[4]==3 || bytes[4]==4) {
        // Exercise dense v3 with extreme biases. Output bias must cancel
        // exactly, even when raw scalar inference would saturate both arms.
        if (!model.predict_packet(rows.data(),rows.size())) return false;
        for (auto v:rows[0].y) if (v) return false;
        auto changed=bytes;
        size_t final=660;
        for (unsigned i=1;i<read(12);++i) final+=12+read(final+4)*(4+read(final));
        std::fill_n(changed.begin()+final+12,32*4,0);
        uint64_t check=14695981039346656037ull;
        for (size_t i=0;i<pos;++i) check=(check^changed[i])*1099511628211ull;
        for (unsigned i=0;i<8;++i) changed[pos+i]=uint8_t(check>>(8*i));
        pk::CountryAiModel unbiased;
        auto compare=rows;
        if (!unbiased.load(changed.data(),changed.size()) ||
            !unbiased.predict_packet(compare.data(),compare.size())) return false;
        for (size_t k=0;k<rows.size();++k) if (rows[k].y!=compare[k].y) return false;
    }
    return true;
}

#ifdef PK_PACKET_TIMING
static void measure(const pk::CountryAiModel &model, std::vector<Row> &rows) {
    std::vector<std::pair<size_t,size_t>> spans;
    for (size_t i=0;i<rows.size();) {
        size_t end=i+1;
        while (end<rows.size() && end-i<16 && std::equal(rows[i].x.begin(),rows[i].x.begin()+120,
                                                        rows[end].x.begin())) ++end;
        spans.emplace_back(i,end-i);
        i=end;
    }
    std::vector<double> times[2];
    uint64_t sums[2]{};
    for (int run=0;run<32;++run) for (int turn=0;turn<2;++turn) {
        const int path=(run+turn)%2;
        const auto start=std::chrono::steady_clock::now();
        for (int repeat=0;repeat<10;++repeat) for (auto [i,n]:spans) {
            if (path) model.infer_packet(&rows[i],n);
            else for (size_t k=i;k<i+n;++k) rows[k].y=model.infer(rows[k].x);
            for (size_t k=i;k<i+n;++k) sums[path]+=uint16_t(rows[k].y[repeat]);
        }
        const auto elapsed=std::chrono::steady_clock::now()-start;
        if (run>=2) times[path].push_back(std::chrono::duration<double,std::nano>(elapsed).count()/(10*rows.size()));
    }
    if (sums[0]!=sums[1]) throw std::runtime_error("changed packet checksum");
    for (auto &t:times) std::sort(t.begin(),t.end());
    std::cout<<"packets="<<spans.size()<<" rows="<<rows.size()<<" median_ns_per_arm="
             <<times[0][14]<<"/"<<times[1][14]<<" p95="<<times[0][28]<<"/"<<times[1][28]<<"\n";
}
#endif

static int verify_one(const char *model_path, const char *vector_path) {
    std::ifstream file(model_path,std::ios::binary), vectors(vector_path);
    std::vector<uint8_t> bytes(std::istreambuf_iterator<char>(file),{});
    pk::CountryAiModel model;
    if (!model.load(bytes.data(),bytes.size())) return 3;
    if (!edge_weights(bytes)) return 18;
    const auto identity=model.hash;
    for (size_t offset : {size_t(0),size_t(8),size_t(12),size_t(660),size_t(668),bytes.size()-1}) {
        bytes[offset]^=128;
        if (model.load(bytes.data(),bytes.size()) || model.hash!=identity) return 4;
        bytes[offset]^=128;
    }
    if (model.load(bytes.data(),bytes.size()-1) || model.load(bytes.data(),65537)) return 5;
    // Re-seal malformed files: rejection must not depend on the checksum.
    for (size_t offset : {size_t(0),size_t(4),size_t(8),size_t(12),size_t(19),
                          size_t(660),size_t(664),size_t(668)}) {
        auto malformed=bytes;
        malformed[offset]^=128;
        uint64_t h=14695981039346656037ull;
        for (size_t i=0;i<malformed.size()-8;++i) h=(h^malformed[i])*1099511628211ull;
        for (unsigned i=0;i<8;++i) malformed[malformed.size()-8+i]=uint8_t(h>>(8*i));
        if (model.load(malformed.data(),malformed.size()) || model.hash!=identity) return 9;
    }
    if (bytes[4]==4) {
        auto bad=bytes;
        bad[20+320+119*2]=1; // a resealed, nonzero reserved upper bound
        uint64_t h=14695981039346656037ull;
        for (size_t i=0;i<bad.size()-8;++i) h=(h^bad[i])*1099511628211ull;
        for (unsigned i=0;i<8;++i) bad[bad.size()-8+i]=uint8_t(h>>(8*i));
        if (model.load(bad.data(),bad.size()) || model.hash!=identity) return 20;
    }
    if (bytes[12]==1) {
        auto linear=bytes;
        linear[4]=3;
        uint64_t h=14695981039346656037ull;
        for (size_t i=0;i<linear.size()-8;++i) h=(h^linear[i])*1099511628211ull;
        for (unsigned i=0;i<8;++i) linear[linear.size()-8+i]=uint8_t(h>>(8*i));
        if (model.load(linear.data(),linear.size()) || model.hash!=identity) return 19;
    }
    std::vector<Row> rows;
    std::vector<pk::CountryAiPrediction> expected_packet;
    std::vector<int> starts;
    int count=0;
    pk::CountryAiFeatureVector x;
    while (vectors>>x[0]) {
        for (size_t i=1;i<x.size();++i) if (!(vectors>>x[i])) return 6;
        auto y=model.infer(x);
        for (auto actual:y) {
            int expected;
            if (!(vectors>>expected) || actual!=expected) return 7;
        }
        if (model.hold_relative()) {
            int start;
            if (!(vectors>>start) || (start!=0 && start!=1) || (!count && !start)) return 12;
            starts.push_back(start);
            pk::CountryAiPrediction target{};
            for (auto &v:target) if (!(vectors>>v)) return 13;
            expected_packet.push_back(target);
        }
        rows.push_back({x,{}});
        ++count;
    }
    if (!vectors.eof() || count<3) return 8;
    for (size_t i=0;i<rows.size();) {
        size_t end=i+1;
        while (end<rows.size() && end-i<16 && std::equal(rows[i].x.begin(),rows[i].x.begin()+120,
                                                        rows[end].x.begin())) ++end;
        if (!matches(model,&rows[i],end-i)) return 10;
        i=end;
    }
    for (size_t i=0;i<starts.size();) {
        size_t end=i+1;
        while (end<starts.size() && !starts[end]) ++end;
        if (!model.predict_packet(&rows[i],end-i)) return 14;
        for (size_t j=i;j<end;++j) if (rows[j].y!=expected_packet[j]) return 15;
        i=end;
    }
    // A mismatched prefix inside a packet must not leak into another row.
    std::array<Row,16> mixed{};
    for (size_t i=0;i<mixed.size();++i) {
        mixed[i].x=rows.front().x;
        mixed[i].x[120+i]=i%2 ? INT16_MIN : INT16_MAX;
        if (i==5 || i==14) mixed[i].x[119]^=32767;
    }
    if (!matches(model,mixed.data(),mixed.size())) return 11;
    model.infer_packet(mixed.data(),0);
    if (model.predict_packet(mixed.data(),0) || model.predict_packet(mixed.data(),17)) return 16;
    if (model.hold_relative() && model.predict_packet(mixed.data(),mixed.size())) return 17;
#ifdef PK_PACKET_TIMING
    measure(model,rows);
#endif
    std::cout<<"PKML_OK vectors="<<count<<" bytes="<<bytes.size()<<" hash="<<identity<<"\n";
    return 0;
}

int main(int argc, char **argv) {
#ifdef PK_VECTOR_BATCH
    if (argc<3 || argc%2==0) return 2;
    for (int i=1;i<argc;i+=2) {
        const int result=verify_one(argv[i],argv[i+1]);
        if (result!=0) return result;
    }
    return 0;
#else
    return argc==3 ? verify_one(argv[1],argv[2]) : 2;
#endif
}
