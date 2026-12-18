import { mount, signal, View } from "nsh";
import type { PlaybackRate } from "../player";
import { VideoPlayerControls } from "./VideoPlayerControls";

export function VideoPlayerControlsFixture() {
  const paused = signal(true);
  const rate = signal<PlaybackRate>(1.5);
  const muted = signal(true);
  const sentencePause = signal(true);
  const maskAll = signal(true);
  const showBilingual = signal(true);
  const blockerEnabled = signal(true);

  return (
    <View class="relative h-[400px] w-[1200px] bg-black">
      <VideoPlayerControls
        paused={paused}
        onTogglePlay={() => paused.set(!paused())}
        currentTimeSec={() => 5}
        durationSec={() => 60}
        onSeek={() => {}}
        sentences={() => [
          {
            index: 0,
            startMs: 0,
            endMs: 3200,
            text: "Welcome.",
            wordCount: 1,
            wpm: 90,
            difficulty: "i-1",
          },
        ]}
        onRepeatSentence={() => {}}
        rate={rate}
        onCycleRate={() => rate.set(rate() === 1.5 ? 1 : 1.5)}
        muted={muted}
        onToggleMute={() => muted.set(!muted())}
        sentencePause={sentencePause}
        onToggleSentencePause={() => sentencePause.set(!sentencePause())}
        maskAll={maskAll}
        onToggleMask={() => maskAll.set(!maskAll())}
        showBilingual={showBilingual}
        hasSecondaryCaptions={() => true}
        onToggleBilingual={() => showBilingual.set(!showBilingual())}
        blockerEnabled={blockerEnabled}
        onToggleBlocker={() => blockerEnabled.set(!blockerEnabled())}
        canCast={() => true}
        casting={() => false}
        onOpenCast={() => {}}
        language={() => "en"}
        visible={() => true}
        videoWidth={() => 1200}
      />
    </View>
  );
}

mount(VideoPlayerControlsFixture);
