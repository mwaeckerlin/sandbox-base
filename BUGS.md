# Bugs

## B1: The pipeline builds the image a second time

Fixed in 1.0.12. The npm script `test:contract` ran `npm run build` before the config contract. The reusable workflow of `mwaeckerlin/scratch` builds the image in its step `build` and runs `npm test` afterwards, so the test step built the product image once more. That build resolved the parent images again; when a parent had been published since the first build, the cache missed and the whole image was built a second time. The config contract builds and checks a private image of its own and does not read the product image.

`test:contract` no longer runs `npm run build`. The new group `pipeline` of `npm test` fails when an npm script of the tests builds an image.

Regression: `tests/pipeline-contract.sh`, `test_reads_built_image`.
