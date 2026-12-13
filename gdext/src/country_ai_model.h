#pragma once
#include <algorithm>
#include <array>
#include <cstdint>
#include <vector>

namespace pk {
using CountryAiFeatureVector = std::array<int16_t, 160>;
using CountryAiPrediction = std::array<int16_t, 32>;

// PKML v1 direct / v2 subtract rounded outputs / v3 subtract before final rounding. All fields little endian; input, activation and output scale = 4096.
// Immutable after configuration. No allocation, floating point or SIMD in infer().
class CountryAiModel {
    struct Span { uint8_t begin, size; };
    struct Layer {
        unsigned in, out, shift;
        std::vector<int32_t> biases;
        std::vector<int8_t> weights;
        std::vector<Span> spans;
    };
    std::vector<Layer> layers;
    CountryAiFeatureVector low{}, high{};
    bool relative=false;
    bool accumulator_relative=false;
    // Format 4: internally broadcast the hold row's food policy to reserved
    // lane 119. The serialized inputs and support envelope stay schema 3.
    bool food_context=false;
public:
    static constexpr unsigned schema = 3;
    uint64_t hash = 0;
    int32_t margin = 0;
    bool hold_relative() const { return relative; }
    bool load(const uint8_t *data, size_t size) {
        if (!data || size < 668 || size > 65536) return false;
        CountryAiModel m;
        uint64_t h = 14695981039346656037ull;
        for (size_t i = 0; i < size - 8; ++i) h = (h ^ data[i]) * 1099511628211ull;
        const uint8_t *p = data;
        auto u32 = [&]() {
            uint32_t n = 0;
            for (unsigned i=0; i<4; ++i) n |= uint32_t(*p++) << (8*i);
            return n;
        };
        if (u32()!=0x4c4d4b50) return false;
        const unsigned format=u32();
        if (format<1 || format>4 || u32()!=schema) return false;
        m.relative=format>=2;
        m.accumulator_relative=format>=3;
        m.food_context=format==4;
        const unsigned count = u32();
        if (m.accumulator_relative && count==1) return false;
        const unsigned risk = u32();
        if ((count!=1 && count!=3 && count!=4) || risk>65535) return false;
        m.margin = risk;
        auto read16 = [&]() { int n=p[0]+256*p[1]; p+=2; return n>=32768 ? n-65536 : n; };
        for (auto &v:m.low) v=static_cast<int16_t>(read16());
        for (auto &v:m.high) v=static_cast<int16_t>(read16());
        for (unsigned i=0;i<160;++i) if (m.low[i]>m.high[i]) return false;
        if (m.food_context && (m.low[119]!=0 || m.high[119]!=0)) return false;
        const unsigned linear[]={160,32}, tiny[]={160,64,32,32}, small[]={160,128,128,64,32};
        const unsigned *dims=count==1 ? linear : count==3 ? tiny : small;
        unsigned products=0, dense_products=0;
        for (unsigned i=0;i<count;++i) {
            if (size_t(p-data)+12 > size-8) return false;
            Layer l{u32(),u32(),u32(),{}, {}, {}};
            if (l.in!=dims[i] || l.out!=dims[i+1] || l.shift<1 || l.shift>24 ||
                size_t(p-data)+l.out*(4+l.in)>size-8) return false;
            for (unsigned k=0;k<l.out;++k) {
                const uint32_t n=u32();
                l.biases.push_back(n<=INT32_MAX ? int32_t(n) : -1-int32_t(~n));
            }
            for (unsigned k=0;k<l.in*l.out;++k,++p)
                l.weights.push_back(int8_t(*p<128 ? *p : int(*p)-256));
            // Trim only exact zero edges in the packet path. The first 120
            // columns are evaluated separately; an empty span still adds bias.
            dense_products+=l.out*(l.in-(i ? 0 : 120));
            l.spans.reserve(l.out);
            for (unsigned j=0;j<l.out;++j) {
                const auto *row=l.weights.data()+j*l.in;
                unsigned begin=i ? 0 : 120, end=l.in;
                while (begin<end && !row[begin]) ++begin;
                while (begin<end && !row[end-1]) --end;
                products+=end-begin;
                l.spans.push_back({uint8_t(begin),uint8_t(end-begin)});
            }
            m.layers.push_back(std::move(l));
        }
        if (size_t(p-data)!=size-8 || !h || u32()!=uint32_t(h) || u32()!=uint32_t(h>>32)) return false;
        // Dispatch once per packet, not per neuron. On dense models variable
        // bounds cost more than the few zero products they avoid.
        if (products*2>dense_products)
            for (auto &layer:m.layers) std::vector<Span>().swap(layer.spans);
        m.hash=h;
        *this=std::move(m);
        return true;
    }
    bool supports(const CountryAiFeatureVector &x) const {
        for (size_t i=0;i<x.size();++i) if (x[i]<low[i] || x[i]>high[i]) return false;
        return hash!=0;
    }
    // The planner always supplies hold at index zero, even when RULES is
    // another row. Never compare logits across states or subtract RULES.
    template<class Candidate>
    bool predict_packet(Candidate *rows, size_t count) const {
        if (!hash || !rows || !count || count>16) return false;
        if (relative) {
            const auto *base=rows[0].x.data();
            if (food_context && base[119]!=0) return false;
            for (size_t k=1;k<count;++k)
                if (!std::equal(base,base+120,rows[k].x.data())) return false;
        }
        if (accumulator_relative) {
            if (layers.front().spans.empty()) packet_kernel<false,true>(rows,count);
            else packet_kernel<true,true>(rows,count);
            return true;
        }
        infer_packet(rows,count);
        if (relative) {
            const auto hold=rows[0].y;
            for (size_t k=0;k<count;++k) {
                auto &y=rows[k].y;
                for (size_t i=0;i<y.size();++i)
                    y[i]=int16_t(std::clamp<int32_t>(int32_t(y[i])-hold[i],-32768,32767));
            }
        }
        return true;
    }

    // Keep the independent scalar path as the bit-exact oracle.
    CountryAiPrediction infer(const CountryAiFeatureVector &x) const {
        CountryAiFeatureVector a=x,b{};
        auto *src=a.data(), *dst=b.data();
        for (const Layer &l:layers) {
            const int64_t scale=int64_t(1)<<l.shift;
            const auto *w=l.weights.data();
            for (unsigned j=0;j<l.out;++j) {
                int64_t sum=l.biases[j];
                for (unsigned i=0;i<l.in;++i) sum+=int32_t(src[i])*(*w++);
                // At most INT32_MAX + 160*32768*128. Ties away from zero.
                const int64_t mag=((sum<0 ? -sum : sum)+scale/2)/scale;
                dst[j]=int16_t(std::clamp<int64_t>(sum<0 ? -mag : mag,
                    &l==&layers.back() ? -32768 : 0,32767));
            }
            std::swap(src,dst);
        }
        CountryAiPrediction y{};
        if (hash) std::copy_n(src,y.size(),y.begin());
        return y;
    }

    // PKML schema 3: only [120,160) depends on the candidate. Share the
    // unrounded first-layer state dot product within this call, never across
    // countries or model loads. Bias, rounding and ReLU still run once per row.
    template<class Candidate>
    void infer_packet(Candidate *rows, size_t count) const {
        if (!count) return;
        if (!hash || layers.empty() || count==1) {
            for (size_t k=0;k<count;++k) rows[k].y=infer(rows[k].x);
            return;
        }
        if (layers.front().spans.empty()) packet_kernel<false>(rows,count);
        else packet_kernel<true>(rows,count);
    }
private:
    template<bool Trim, bool Delta=false, class Candidate>
    void packet_kernel(Candidate *rows, size_t count) const {
        constexpr unsigned state=120;
        const auto &first=layers.front();
        const auto *base=rows[0].x.data();
        std::array<int32_t,128> prefix;
        // Every partial dot fits int32: 160 * 32768 * 128 = 671088640.
        // Add the signed int32 bias only after widening to int64.
        for (unsigned j=0;j<first.out;++j) {
            const auto *w=first.weights.data()+j*first.in;
            int32_t sum=0;
            for (unsigned i=0;i<state;++i) sum+=int32_t(base[i])*w[i];
            // Only the packet decision path knows the committed policy.
            // infer()/infer_packet() remain raw, unconditioned scalar oracles.
            if constexpr (Delta) {
                if (food_context) sum+=int32_t(base[120])*w[119];
            }
            prefix[j]=sum;
        }
        std::array<int16_t,128> a,b;
        // v3 stores only the hold row's final hidden activations. Width
        // is 32 or 64, ReLU bounds each value to [0,32767]. The difference
        // fits int16; the output bias cancels before rounding or saturation.
        std::array<int16_t,Delta ? 64 : 0> anchor;
        static_assert(sizeof(a)+sizeof(b)+sizeof(prefix)+sizeof(anchor)<=16384);
        for (size_t k=0;k<count;++k) {
            const int16_t *src=rows[k].x.data();
            if (k && !std::equal(base,base+state,src)) {
                rows[k].y=infer(rows[k].x);
                continue;
            }
            auto *dst=a.data();
            for (const Layer &l:layers) {
                const bool shared=&l==&first;
                const auto *w=l.weights.data();
                const int64_t scale=int64_t(1)<<l.shift;
                const int64_t floor=&l==&layers.back() ? -32768 : 0;
                const unsigned begin=shared ? state : 0;
                if constexpr (Delta) {
                    if (&l==&layers.back()) {
                        if (!k) {
                            std::copy_n(src,l.in,anchor.begin());
                            rows[0].y.fill(0);
                            break;
                        }
                        auto *hidden=dst==a.data() ? b.data() : a.data();
                        for (unsigned i=0;i<l.in;++i)
                            hidden[i]=int16_t(int32_t(src[i])-anchor[i]);
                    }
                }
                for (unsigned j=0;j<l.out;++j,w+=l.in) {
                    int32_t dot=shared ? prefix[j] : 0;
                    if constexpr (!Trim) {
                        for (unsigned i=begin;i<l.in;++i) dot+=int32_t(src[i])*w[i];
                    } else {
                        const Span span=l.spans[j];
                        const auto *input=src+span.begin;
                        const auto *weight=w+span.begin;
                        const unsigned width=span.size;
                        for (unsigned i=0;i<width;++i) dot+=int32_t(input[i])*weight[i];
                    }
                    const int64_t sum=Delta && &l==&layers.back() ? dot : int64_t(l.biases[j])+dot;
                    const int64_t mag=((sum<0 ? -sum : sum)+scale/2)>>l.shift;
                    dst[j]=int16_t(std::clamp<int64_t>(sum<0 ? -mag : mag,floor,32767));
                }
                src=dst;
                dst=dst==a.data() ? b.data() : a.data();
            }
            if (!Delta || k) std::copy_n(src,rows[k].y.size(),rows[k].y.begin());
        }
    }
};

// Append only: the ordinal is part of PKAI and the simulation hash.
enum class AiPolicy : uint8_t { RULES, SHADOW, HYBRID, GUARDED };
constexpr uint64_t GUARDED_TINY_HASH = 0xc8cadfd836976b4dULL;
// Veto only: both horizons must show a fiscal improvement and no predicted
// deterioration in population, hunger, satisfaction or essential needs.
inline bool country_ai_guarded_forecast(int64_t score,const CountryAiPrediction &y) {
    if (score<=0) return false;
    for (int i : {0,16}) {
        if (y[i]<0 || y[i+1]>0 || y[i+2]<0 || y[i+3]<0 || y[i+4]<=0 || y[i+5]<=0) return false;
    }
    return true;
}
struct AiExperiment {
    AiPolicy policy=AiPolicy::RULES;
    CountryAiModel model;
    // Only the isolated headless training harness supplies an intervention.
    int64_t day=-1;
    int32_t slot=-1, action=-1;
    bool survey=false; // Diagnostic only; no change to policy or continuation.
};
} // namespace pk
