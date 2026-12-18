package com.microsoft.migration.assets.worker.util;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;

class StorageUtilTest {
    @Test
    void thumbnailKey() {
        assertEquals("a_thumbnail.png", StorageUtil.getThumbnailKey("a.png"));
        assertEquals("a.b_thumbnail.jpg", StorageUtil.getThumbnailKey("a.b.jpg"));
        assertEquals("noext_thumbnail", StorageUtil.getThumbnailKey("noext"));
        assertEquals(".hidden_thumbnail", StorageUtil.getThumbnailKey(".hidden"));
    }

    @Test
    void extension() {
        assertEquals(".png", StorageUtil.getExtension("a.png"));
        assertEquals(".gz", StorageUtil.getExtension("a.tar.gz"));
        assertEquals("", StorageUtil.getExtension("noext"));
        assertEquals("", StorageUtil.getExtension(".hidden"));
    }
}
