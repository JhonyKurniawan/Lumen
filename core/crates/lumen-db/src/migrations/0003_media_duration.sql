-- Add optional formatted duration (e.g. "12:34") to media cards for video thumbnails.
ALTER TABLE media ADD COLUMN duration TEXT;
