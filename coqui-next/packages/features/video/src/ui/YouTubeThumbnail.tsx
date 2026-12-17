import { NocheIcon } from '@coqui/ui';
import { useState } from 'react';
import { VIDEO_WORDING } from '../wording.ts';
import { youTubeThumbnailUrl } from '../youtube-urls.ts';
import './video-styles.css';

export interface YouTubeThumbnailProps {
  readonly videoId: string | null;
  readonly width: number;
  readonly height: number;
  readonly borderRadius?: number | undefined;
  readonly testId?: string | undefined;
}

/** Rounded YouTube thumbnail with a Noche placeholder when offline or empty. */
export function YouTubeThumbnail({
  videoId,
  width,
  height,
  borderRadius = 8,
  testId,
}: YouTubeThumbnailProps) {
  // A failed load belongs to one video: a new id gets its own try.
  const [failedId, setFailedId] = useState<string | null>(null);
  const failed = failedId !== null && failedId === videoId;
  const showImage = videoId !== null && videoId !== '' && !failed;

  return (
    <span
      className="coqui-video-thumb"
      style={{
        width: `${String(width)}px`,
        height: `${String(height)}px`,
        borderRadius: `${String(borderRadius)}px`,
      }}
    >
      {showImage ? (
        <img
          src={youTubeThumbnailUrl(videoId)}
          alt={VIDEO_WORDING.videoThumbnail}
          width={width}
          height={height}
          data-testid={testId}
          className="coqui-video-thumb-img"
          onError={() => {
            setFailedId(videoId);
          }}
        />
      ) : (
        <NocheIcon icon="video" size={20} />
      )}
    </span>
  );
}
