#include "economy_trade_order_slots.h"
#include <cassert>

int main() {
    pk::TradeOrderSlots one{1, {}};
    assert(one.reserve_line(2, 7));
    assert(!one.reserve_line(7, 2));
    assert(!one.reserve_line(2, 8));
    for (int i = 2; i <= 16; ++i) assert(one.reserve_line(2, 7));
    assert(!one.reserve_line(2, 7));
    assert(one.remaining == 0);
    pk::TradeOrderSlots two{2, {}};
    for (int i = 1; i <= 17; ++i) assert(two.reserve_line(2, 7));
    assert(two.remaining == 0);
    assert(!two.reserve_line(3, 7));
}
