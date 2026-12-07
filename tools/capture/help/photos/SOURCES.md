# Sources of the guide's own demo photos

Pictures some of the guide's scenes add to the demo project's photos (`setup` "guidePhotos" in
`scripts/readme-screenshots.sh`), beside the README's in `tools/capture/readme/photos`. The same rules hold: every photo
is in the public domain, as stated on its Wikimedia Commons file page (its licence template and category, not a search
filter); none shows a person, a logo or a brand. Each was downloaded as the 1280-px-wide thumbnail and saved again as
JPEG with no metadata; nothing else was changed.

`details.json` gives each the camera details the screenshot script stamps on its copy (`photos.swift --place`), and the
owl and the fox a focus point on the eyes, as EXIF's SubjectArea, for the Viewer's Focus Point and Scores. The fox,
sharp against soft grass and water, is Focus Peaking's.

"Public domain (PD-USGov-FWS)" is a work of the US Fish and Wildlife Service, "Public domain (PD-USGov-USDA-FS)" one of
the US Forest Service: US federal government works.

| File | Original title | Author | Licence | Location | Source page |
| --- | --- | --- | --- | --- | --- |
| Great horned owl.jpg | Great horned owl along lower Columbia River (51903790929) | USFWS Pacific | Public domain (PD-USGov-FWS) | United States: Julia Butler Hansen Refuge, Washington | https://commons.wikimedia.org/wiki/File:Great_horned_owl_along_lower_Columbia_River_(51903790929).jpg |
| Meyers Creek.jpg | Meyers Creek Trailhead sign Custer Gallatin NF 3W6A4234 (53093734309) | Forest Service - Northern Region | Public domain (PD-USGov-USDA-FS) | United States: Meyers Creek Trailhead, Custer Gallatin National Forest, Montana | https://commons.wikimedia.org/wiki/File:Meyers_Creek_Trailhead_sign_Custer_Gallatin_NF_3W6A4234_(53093734309).jpg |
| Red fox.jpg | Red fox at Kigigak Island (53707960349) | USFWSAlaska (Lisa Hupp) | Public domain (PD-USGov-FWS) | United States: Kigigak Island, Yukon Delta National Wildlife Refuge, Alaska | https://commons.wikimedia.org/wiki/File:Red_fox_at_Kigigak_Island_(53707960349).jpg |

## Notes

- **Meyers Creek.jpg** is for Live Text: the sign's words are found on the Mac. It has the Forest Service's hiker symbol
  and no agency shield. Signs with the National Park Service's arrowhead or the BLM's logo were passed over.
- **The RAW** in the guide's RAW edits scene is a real one: the owner's own photo of a ground squirrel,
  `2023_08_07_164049_1.ARW`, with its XMP sidecar and the Capture One session settings that hold its edits
  (`CaptureOne/Settings1680/2023_08_07_164049_1.ARW.cos`), used with the owner's permission. At 59 MB it stays out of
  the repository: `scripts/readme-screenshots.sh` copies it from `~/Library/Caches/browsey-dev/guide-raw`, laid out as
  the session keeps it, and the scene says so where it isn't there.
