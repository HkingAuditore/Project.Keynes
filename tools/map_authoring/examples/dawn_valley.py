"""A sheltered river basin with wooded western foothills and eastern plains."""


def generate(ctx):
    elevation = []
    rain = []
    mountains = []
    for row, col, index in ctx.cells():
        x = ctx.nx(col)
        y = ctx.ny(row)
        coast = ctx.smoothstep(0.39, 0.24, ctx.cyl_dist(x, y, 0.50, 0.48))
        ridge = ctx.smoothstep(0.19, 0.04, ctx.cyl_dist(x, y, 0.48, 0.25))
        slope = abs(x - 0.5) * 0.16 + (0.65 - y) * 0.16
        noise = ctx.fbm(col, row, 7, 2.5, 3)
        elevation.append(ctx.clamp(0.34 + coast * (0.27 + slope + 0.19 * ridge + noise * 0.03)))
        rain.append(ctx.clamp(0.83 - x * 0.36 + noise * 0.08))
        mountains.append(ridge)
    river = [[ctx.width // 2, row] for row in range(ctx.height // 4, ctx.height * 4 // 5)]
    return {"elevation": elevation, "sea_level": ctx.sea_level, "hints": {
        "carve_rivers": [{"cells": river, "depth": 0.057, "width": 1}],
        "moisture_paint": {"values": rain, "mix": 0.85},
        "highland_paint": {"values": mountains, "mix": 0.7},
    }}
