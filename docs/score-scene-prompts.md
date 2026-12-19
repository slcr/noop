# Score detail photography

Generated with the built-in image generation tool in Codex. The 1536 × 1024 PNGs are in `Strand/Resources/ScoreScenes.xcassets`. Each prompt below is the full request: a shared style paragraph, then the scene.

The look is soft and pastel on purpose: a recognizable subject in the lower third at the sides of the phone crop (the detail screen anchors the photo to the bottom and puts the score ring over the lower middle), a calm light sky above, low contrast. An earlier set was too hazy and empty to read on a phone; a vivid, saturated set read as loud postcards.

## Effort (`scoreEffort.png`)

One original full-bleed landscape, 1536x1024 horizontal 3:2 PNG. Gentle photographic matte painting with a dreamy diffusion filter, airy softly blended pastel color, luminous high key but preserve hue, velvety lifted shadows, low contrast, soft bloom and layers of atmospheric haze. Recognizable graceful shapes, delicately defocused foreground, quiet naturalistic detail. The entire upper half is calm light sky. Compose for a later crop retaining only x=23% to 77% of the width, anchored at bottom. Place the two identifying accents well INSIDE this area in the lower third at 29% and 71% of total canvas width, with open quiet space between. Continue landscape naturally to outer margins. No graphics, circles, sun or moon disc, borders, lettering, watermarks, people, animals, buildings, roads, trails, fences or logos. Avoid black, harsh edges, crunchy texture, HDR, saturated orange or red, dramatic lighting and vignette.
A hazy Mojave desert valley in soft early evening. Pale blue-lavender overhead gently fades to pale peach low in sky, delicate wisps. Layered lavender mountains melting into luminous dust. Two distinctive branching Joshua trees with airy spiky yucca crowns in muted smoky violet sage, one at 29% of frame width and a smaller one at 71%, bases near bottom, tallest crown just below halfway down. Soft champagne golden dry grasses, scattered sandy stones and low silvery scrub catching diffuse light.

## Charge (`scoreCharge.png`)

One original full-bleed landscape, 1536x1024 horizontal 3:2 PNG. Gentle photographic matte painting with a dreamy diffusion filter, airy softly blended pastel color, luminous high key but preserve hue, velvety lifted shadows, low contrast, soft bloom and layers of atmospheric haze. Recognizable graceful shapes, delicately defocused foreground, quiet naturalistic detail. The entire upper half is calm light sky. Compose for a later crop retaining only x=23% to 77% of the width, anchored at bottom. Place the two identifying accents well INSIDE this area in the lower third at 29% and 71% of total canvas width, with open quiet space between. Continue landscape naturally to outer margins. No graphics, circles, sun or moon disc, borders, lettering, watermarks, people, animals, buildings, roads, trails, fences or logos. Avoid black, harsh edges, crunchy texture, HDR, saturated orange or red, dramatic lighting and vignette.
A rolling summer meadow. Powder blue sky with a few soft feather-edged white clouds. Softly overlapping green-gold hills with broad curves of sage shade receding into pale blue haze. A breeze through delicate grasses with graceful sprays of pastel lilac bellflowers, creamy white daisies and pale yellow buttercups rising at 29% and 71% across the foreground. An open sunlit grassy fold through the middle.

## Rest (`scoreRest.png`)

One original full-bleed landscape, 1536x1024 horizontal 3:2 PNG. Gentle photographic matte painting with a dreamy diffusion filter, airy softly blended pastel color, luminous high key but preserve hue, velvety lifted shadows, low contrast, soft bloom and layers of atmospheric haze. Recognizable graceful shapes, delicately defocused foreground, quiet naturalistic detail. The entire upper half is calm light sky. Compose for a later crop retaining only x=23% to 77% of the width, anchored at bottom. Place the two identifying accents well INSIDE this area in the lower third at 29% and 71% of total canvas width, with open quiet space between. Continue landscape naturally to outer margins. No graphics, circles, sun or moon disc, borders, lettering, watermarks, people, animals, buildings, roads, trails, fences or logos. Avoid black, harsh edges, crunchy texture, HDR, saturated orange or red, dramatic lighting and vignette.
A tranquil blue-hour alpine lake in luminous light twilight. Soft pastel periwinkle sky fading to lavender and a sliver of shell pink along the horizon, a few faint tiny pinpoint stars. Hazy overlapping blue-lilac mountain ridges reflected in a still pale blue lake with delicate horizontal ripples. Two small wooded points with soft mist-blue pine silhouettes reaching inward to 29% and 71% of frame width, framing an open lake. Light and dreamy, tender cool tones, no darkness.

## Dark variants

ImageMagick grade applied to each original without reframing.

    magick input.png -modulate 100,90 -evaluate multiply 0.70 -channel R -evaluate multiply 0.96 -channel B -evaluate multiply 1.04 +channel output-dark.png
