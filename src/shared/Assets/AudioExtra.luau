-- Empty on purpose. Upstream RoWorld keeps its sounds from the studio's other games (BedWars' countdown, the crate show) here; their owner
-- did not license them to this fork, so every name plays from Assets/Audio (Creator Store sounds)
-- or Assets/AudioOwn (our own). Do not run upstream's tools/assets/upload_*sfx*.py / upload_audio.py:
-- they would write upstream's ids back.
return {
	sfx = {},
}
