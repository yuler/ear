import { loadLessonFromEntry } from "../library/index";
import type { LibraryEntry } from "../library/types";
import { sentencesFromCues } from "../youtube/captions";
import { hostFetch } from "../youtube/host";
import { loadLesson } from "../youtube/parse";
import type { CaptionCue, Sentence } from "../youtube/types";

export type LoadedLessonCaptions = {
  cues: CaptionCue[];
  sentences: Sentence[];
};

/**
 * Loads raw captions for a video lesson from local library or remote fetch,
 * mapping cues 1:1 into sentences (falling back to legacy stored sentences only if cues are absent).
 */
export async function fetchLessonCaptions(
  entry: LibraryEntry,
): Promise<LoadedLessonCaptions> {
  try {
    const loaded = await loadLessonFromEntry(entry).catch(() => null);
    let res =
      loaded && (loaded.cues?.length > 0 || loaded.sentences?.length > 0)
        ? loaded
        : null;

    if (!res && entry.url) {
      res = await loadLesson(entry.url, hostFetch).catch(() => null);
    }

    const cues = res?.cues ?? [];
    const secondaryCues = res?.secondaryCues ?? [];
    const sentences =
      cues.length > 0
        ? sentencesFromCues(cues, secondaryCues)
        : (res?.sentences ?? []);
    return { cues, sentences };
  } catch {
    return { cues: [], sentences: [] };
  }
}
