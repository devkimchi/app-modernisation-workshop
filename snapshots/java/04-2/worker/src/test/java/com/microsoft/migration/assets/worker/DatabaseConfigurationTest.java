package com.microsoft.migration.assets.worker;

import org.junit.jupiter.api.Test;
import org.springframework.boot.env.PropertiesPropertySourceLoader;
import org.springframework.core.env.StandardEnvironment;
import org.springframework.core.io.ClassPathResource;

import static org.junit.jupiter.api.Assertions.*;

class DatabaseConfigurationTest {

    private StandardEnvironment load(String... files) throws Exception {
        StandardEnvironment env = new StandardEnvironment();
        for (String f : files) {
            var sources = new PropertiesPropertySourceLoader().load(f, new ClassPathResource(f));
            for (var s : sources) env.getPropertySources().addFirst(s);
        }
        return env;
    }

    @Test
    void defaultProfileUsesPasswordlessTlsAndNoSchemaChanges() throws Exception {
        var env = load("application.properties");
        String url = env.getProperty("spring.datasource.url");
        assertTrue(url.contains("sslmode=verify-full"));
        assertTrue(url.contains("sslfactory=org.postgresql.ssl.DefaultJavaSSLFactory"));
        assertFalse(url.contains("localhost"));
        assertNull(env.getProperty("spring.datasource.password"));
        assertEquals("true", env.getProperty("spring.datasource.azure.passwordless-enabled"));
        assertEquals("1800000", env.getProperty("spring.datasource.hikari.max-lifetime"));
        assertEquals("validate", env.getProperty("spring.jpa.hibernate.ddl-auto"));
        assertFalse(env.getProperty("spring.cloud.azure.servicebus.namespace").contains(".servicebus.windows.net"));
    }

    @Test
    void devProfileKeepsLocalBehavior() throws Exception {
        var env = load("application.properties", "application-dev.properties");
        assertTrue(env.getProperty("spring.datasource.url").startsWith("jdbc:postgresql://localhost:5432/"));
        assertEquals("false", env.getProperty("spring.datasource.azure.passwordless-enabled"));
        assertEquals("update", env.getProperty("spring.jpa.hibernate.ddl-auto"));
    }
}
