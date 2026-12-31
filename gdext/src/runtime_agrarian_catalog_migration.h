#pragma once
#include <cstdint>

namespace pk {
// PKCN 23 keeps all IDs and research slots. Existing completions are retained.
constexpr uint64_t INDUSTRY_PRIOR_COUNTRY = 270366312408786960ULL;
constexpr uint64_t INDUSTRY_CURRENT_COUNTRY = 17987371572350339646ULL;
constexpr bool industry_country_migration(uint32_t version, uint64_t saved, uint64_t current) {
    return version == 23 && saved == INDUSTRY_PRIOR_COUNTRY && current == INDUSTRY_CURRENT_COUNTRY;
}
// ECP2 75 embeds PKEC 77. Normal and crowdfunding catalogs have separate
// identities. Recipes changed quantities, but kept all role and input spans.
constexpr bool industry_economy_migration(int64_t saved, int64_t current,
        int64_t saved_buildings, int64_t current_buildings) {
    if (current_buildings != 67300869693145880LL) {
        return false;
    }
    if (saved_buildings == 64616666346108689LL) {
        return (saved == 18202174357807097LL && current == 71246904083376571LL) ||
            (saved == 55408614375524039LL && current == 43286708525238583LL);
    }
    if (saved_buildings == 4327035530040062LL) {
        return (saved == 18876290550624861LL && current == 71246904083376571LL) ||
            (saved == 19142570097644987LL && current == 43286708525238583LL);
    }
    return false;
}
static_assert(!industry_country_migration(22, INDUSTRY_PRIOR_COUNTRY, INDUSTRY_CURRENT_COUNTRY));
static_assert(!industry_country_migration(23, INDUSTRY_PRIOR_COUNTRY + 1, INDUSTRY_CURRENT_COUNTRY));
static_assert(!industry_economy_migration(55408614375524039LL, 71246904083376571LL,
    64616666346108689LL, 67300869693145880LL));
static_assert(!industry_economy_migration(19142570097644987LL, 71246904083376571LL,
    4327035530040062LL, 67300869693145880LL));
static_assert(!industry_economy_migration(18202174357807097LL, 71246904083376571LL,
    64616666346108688LL, 67300869693145880LL));
// Country POD publication combines technology identity with political regimes.
constexpr uint64_t AGRARIAN_PRIOR_COUNTRY_POD = 3811622189754818ULL ^ 4807462111660984314ULL;
constexpr uint64_t AGRARIAN_CURRENT_COUNTRY_POD = 46987535104584999ULL ^ 4807462111660984314ULL;
constexpr uint64_t AGRARIAN_PRIOR_COUNTRY_CATALOG = 9201230756301747072ULL;
constexpr uint64_t AGRARIAN_CURRENT_COUNTRY_CATALOG = 5319871879908624680ULL;
// Ordered IDs, storage and costs are unchanged. Pin both catalog endpoints.
// Investment law text and gates changed. Tech IDs, costs, prerequisites,
// research progress and all economic column indices retain their meanings.
constexpr uint64_t INVESTMENT_COUNTRY_POD = 35994590647403970ULL ^ 5408674312028053443ULL;
constexpr uint64_t INVESTMENT_COUNTRY_CATALOG = 16161637004902112818ULL;
constexpr bool agrarian_route_migration(uint32_t version, uint64_t saved, uint64_t current) {
    return version == 20 && saved == AGRARIAN_PRIOR_COUNTRY_CATALOG &&
        (current == AGRARIAN_CURRENT_COUNTRY_CATALOG || current == INVESTMENT_COUNTRY_CATALOG);
}
constexpr bool investment_catalog_migration(uint32_t version, uint64_t saved, uint64_t current) {
    return version == 20 && saved == AGRARIAN_CURRENT_COUNTRY_CATALOG && current == INVESTMENT_COUNTRY_CATALOG;
}
static_assert(!investment_catalog_migration(21, AGRARIAN_CURRENT_COUNTRY_CATALOG, INVESTMENT_COUNTRY_CATALOG));
static_assert(!investment_catalog_migration(20, AGRARIAN_CURRENT_COUNTRY_CATALOG + 1, INVESTMENT_COUNTRY_CATALOG));
static_assert(!agrarian_route_migration(19, 9201230756301747072ULL, 5319871879908624680ULL));
static_assert(!agrarian_route_migration(20, 9201230756301747073ULL, 5319871879908624680ULL));
static_assert(!agrarian_route_migration(20, 9201230756301747072ULL, 5319871879908624681ULL));
}

namespace pk {
// ECP2 and the embedded economy payload both identify the complete catalog.
// This pair differs only in the four agrarian research predicates (PKCN 20).
constexpr bool economy_agrarian_route_migration(int64_t saved, int64_t current) {
    return (saved == 43658187420138704LL && current == 24728689617102018LL) ||
        ((saved == 43658187420138704LL || saved == 24728689617102018LL) && current == 5234923421267803LL);
}
static_assert(!economy_agrarian_route_migration(43658187420138705LL, 24728689617102018LL));
static_assert(!economy_agrarian_route_migration(43658187420138704LL, 24728689617102019LL));
}
