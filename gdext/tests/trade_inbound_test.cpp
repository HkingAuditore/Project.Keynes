#include "economy_trade_inbound.h"
#include <cassert>
#include <vector>
struct Orders {
    std::vector<int> destinations, cargo_delivered, line_offsets, line_goods;
    std::vector<int64_t> line_quantities;
    int size() const { return static_cast<int>(destinations.size()); }
};
int main() {
    // Cells 0 and 1 share a market. The second order awaits payment only.
    Orders orders{{0,1,1,2},{0,1,0,0},{0,2,3,4,5},{7,8,7,7,7},{10,3,100,5,21}};
    const std::vector<int> markets{4,4,5};
    pk::TradeInbound incoming;
    incoming.build(orders, markets);
    assert(incoming.quantity(4,7) == 15);
    assert(incoming.quantity(4,8) == 3);
    assert(incoming.quantity(5,7) == 21);
    assert(incoming.quantity(5,8) == 0);
    orders.cargo_delivered.assign(4,1);
    incoming.build(orders, markets);
    assert(incoming.quantity(4,7) == 0);
    assert(incoming.quantity(5,7) == 0);
    Orders large{{0,1},{0,0},{0,1,2},{7,7},{INT64_MAX,1}};
    incoming.build(large, markets);
    int64_t sat = 0;
    assert(incoming.quantity(4,7,&sat) == INT64_MAX && sat == 1);
    incoming.build(Orders{}, markets);
    assert(incoming.quantity(4,7) == 0);
}
