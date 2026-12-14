# 1. Map technology

I decided on D3 for the map over Leaflet in October 2026. This note explains why for the record.

## What the map needs

The model outputs are by GADM 4.1 region, so the map draws GADM boundaries whichever library draws them. The design needs whole regions, for things like an outline around a group of regions, only country borders when you're zoomed out to Africa, and keyboard focus on a region. It also needs a flat grey for places the model doesn't cover, and no basemap underneath. And I'd like the same map to work in other projects as well, which might be in different frameworks. Another consideration from previous team projects is Brazil and its 5572 districts which posed a challenging case that I've accounted for.

## What was considered

- Leaflet, drawing whole regions from TopoJSON, with no basemap
- D3, drawing whole regions from TopoJSON, in a library that doesn't depend on any specific framework
- Leaflet with grout's vector tiles

## What was decided upon

D3. The map is drawn with `d3-geo`, `d3-zoom` and `d3-selection` inside CHARM (Charts, Hotspots And Region Maps), a small TypeScript library with no framework in it, and a thin React wrapper around it.

Leaflet would have worked, but the design never needed its basemap or tiles, only drawing shapes, panning and zooming. D3 gives more control over what's drawn, and the map can be reused in other projects whatever framework they're in, the same idea as skadi-chart. I talked it through with the team (David, Mantra and Emma) before settling on it. grout's tiles were not going to work because tiles cut regions at their edges.

## What it means

- Pan, zoom, touch, the zoom buttons and keyboard access are the app's own to build, though `d3-zoom` handles the gestures
- The app picks the projection. It's equal-area, which Bob Verity agreed with
- On a globe, which way a shape's outline runs matters, so the map fixes any shape that runs the wrong way as it loads
- For big countries like Brazil, the map loads regions by area, simplifies them by zoom level with `topojson-simplify`, and switches to Canvas above a certain number of shapes, so it doesn't need tiles
- The PNG download and the report's static map use the same component as the map on screen
