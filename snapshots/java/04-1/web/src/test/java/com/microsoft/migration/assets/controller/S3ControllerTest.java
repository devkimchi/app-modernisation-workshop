package com.microsoft.migration.assets.controller;

import com.microsoft.migration.assets.model.S3StorageItem;
import com.microsoft.migration.assets.service.StorageService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.io.ByteArrayInputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.time.Instant;
import java.util.Arrays;

import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class S3ControllerTest {

    private StorageService storage;
    private MockMvc mvc;

    @BeforeEach
    void setUp() {
        storage = mock(StorageService.class);
        mvc = MockMvcBuilders.standaloneSetup(new S3Controller(storage), new HomeController())
                .setViewResolvers(new org.springframework.web.servlet.view.InternalResourceViewResolver("/WEB-INF/", ".html"))
                .build();
    }

    private S3StorageItem item(String key) {
        return new S3StorageItem(key, key, 1L, Instant.EPOCH, Instant.EPOCH, "/storage/view/" + key);
    }

    @Test
    void rootRedirectsToStorage() throws Exception {
        mvc.perform(get("/")).andExpect(status().is3xxRedirection()).andExpect(redirectedUrl("/storage"));
    }

    @Test
    void listShowsObjects() throws Exception {
        when(storage.listObjects()).thenReturn(Arrays.asList(item("a.png")));
        mvc.perform(get("/storage")).andExpect(status().isOk()).andExpect(view().name("list"))
                .andExpect(model().attributeExists("objects"));
    }

    @Test
    void uploadFormView() throws Exception {
        mvc.perform(get("/storage/upload")).andExpect(status().isOk()).andExpect(view().name("upload"));
    }

    @Test
    void uploadSuccessRedirectsToList() throws Exception {
        MockMultipartFile f = new MockMultipartFile("file", "a.png", "image/png", "x".getBytes());
        mvc.perform(multipart("/storage/upload").file(f))
                .andExpect(redirectedUrl("/storage"))
                .andExpect(flash().attribute("success", "File uploaded successfully"));
        verify(storage).uploadObject(f);
    }

    @Test
    void uploadEmptyFileRedirectsBackWithError() throws Exception {
        MockMultipartFile f = new MockMultipartFile("file", "a.png", "image/png", new byte[0]);
        mvc.perform(multipart("/storage/upload").file(f))
                .andExpect(redirectedUrl("/storage/upload"))
                .andExpect(flash().attribute("error", "Please select a file to upload"));
        verify(storage, never()).uploadObject(any());
    }

    @Test
    void uploadIoFailureRedirectsBackWithError() throws Exception {
        MockMultipartFile f = new MockMultipartFile("file", "a.png", "image/png", "x".getBytes());
        doThrow(new IOException("disk")).when(storage).uploadObject(any());
        mvc.perform(multipart("/storage/upload").file(f))
                .andExpect(redirectedUrl("/storage/upload"))
                .andExpect(flash().attribute("error", "Failed to upload file: disk"));
    }

    @Test
    void viewPageFound() throws Exception {
        when(storage.listObjects()).thenReturn(Arrays.asList(item("a.png")));
        mvc.perform(get("/storage/view-page/a.png")).andExpect(status().isOk())
                .andExpect(view().name("view")).andExpect(model().attributeExists("object"));
    }

    @Test
    void viewPageNotFoundRedirects() throws Exception {
        when(storage.listObjects()).thenReturn(Arrays.asList(item("a.png")));
        mvc.perform(get("/storage/view-page/zzz"))
                .andExpect(redirectedUrl("/storage"))
                .andExpect(flash().attribute("error", "Image not found"));
    }

    @Test
    void viewObjectStreamsOctetStream() throws Exception {
        when(storage.getObject("a")).thenReturn(new ByteArrayInputStream("bytes".getBytes()));
        mvc.perform(get("/storage/view/a")).andExpect(status().isOk())
                .andExpect(content().contentType("application/octet-stream"))
                .andExpect(content().string("bytes"));
    }

    @Test
    void viewObjectMissingIs404() throws Exception {
        when(storage.getObject("a")).thenThrow(new FileNotFoundException("x"));
        mvc.perform(get("/storage/view/a")).andExpect(status().isNotFound());
    }

    @Test
    void deleteSuccessAndFailureRedirect() throws Exception {
        mvc.perform(post("/storage/delete/a")).andExpect(redirectedUrl("/storage"))
                .andExpect(flash().attribute("success", "File deleted successfully"));
        doThrow(new IOException("bad")).when(storage).deleteObject("b");
        mvc.perform(post("/storage/delete/b")).andExpect(redirectedUrl("/storage"))
                .andExpect(flash().attribute("error", "Failed to delete file: bad"));
    }
}
