package com.ludoworldfree.backend.admin;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.google.auth.oauth2.GoogleCredentials;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

@Service
public class AdminCloudOverviewService {
    private static final Logger log = LoggerFactory.getLogger(AdminCloudOverviewService.class);
    private static final String SCOPE = "https://www.googleapis.com/auth/cloud-platform";
    private final ObjectMapper mapper;
    private final HttpClient http = HttpClient.newBuilder().connectTimeout(java.time.Duration.ofSeconds(5)).build();
    private final String projectId, region, service, billingTable, queryProject, sqlInstance;
    private final int maxInstances, concurrency;
    private final String cpu, memory;
    private volatile Map<String, Object> cachedMetrics;
    private volatile long metricsCachedAt;
    private volatile Map<String, Object> cachedCosts;
    private volatile long costsCachedAt;

    public AdminCloudOverviewService(ObjectMapper mapper,
            @Value("${cloud.project-id:}") String projectId,
            @Value("${cloud.region:europe-west1}") String region,
            @Value("${cloud.run.service:ludo-websocket-backend}") String service,
            @Value("${cloud.run.max-instances:5}") int maxInstances,
            @Value("${cloud.run.concurrency:500}") int concurrency,
            @Value("${cloud.run.cpu:1}") String cpu,
            @Value("${cloud.run.memory:1Gi}") String memory,
            @Value("${cloud.billing.export-table:}") String billingTable,
            @Value("${cloud.billing.query-project-id:}") String queryProject,
            @Value("${cloud.sql.instance-id:}") String sqlInstance) {
        this.mapper = mapper; this.projectId = projectId; this.region = region; this.service = service;
        this.maxInstances = maxInstances; this.concurrency = concurrency; this.cpu = cpu; this.memory = memory;
        this.billingTable = billingTable; this.queryProject = queryProject; this.sqlInstance = sqlInstance;
    }

    public Map<String, Object> overview() {
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("asOf", Instant.now().toString());
        Map<String, Object> backend = new LinkedHashMap<>();
        backend.put("service", service); backend.put("region", region); backend.put("cpu", cpu); backend.put("memory", memory);
        backend.put("maxInstances", maxInstances); backend.put("concurrencyPerInstance", concurrency);
        backend.put("sqlInstance", sqlInstance);
        result.put("backend", backend);
        result.put("metrics", metrics());
        result.put("cost", costs());
        return result;
    }

    private synchronized Map<String, Object> metrics() {
        if (cachedMetrics != null && System.currentTimeMillis() - metricsCachedAt <
                (Boolean.TRUE.equals(cachedMetrics.get("available")) ? 60_000 : 15_000)) return cachedMetrics;
        Map<String, Object> out = new LinkedHashMap<>();
        if (projectId.isBlank()) return cacheMetrics(unavailable(out, "Cloud project is not configured for metrics."));
        try {
            // Cloud Run CPU and memory utilization are DELTA distribution metrics; mean alignment is invalid.
            JsonNode cpu = latest("run.googleapis.com/container/cpu/utilizations", "ALIGN_PERCENTILE_95");
            JsonNode memory = latest("run.googleapis.com/container/memory/utilizations", "ALIGN_PERCENTILE_95");
            JsonNode instances = latest("run.googleapis.com/container/instance_count", "ALIGN_MAX", "REDUCE_SUM");
            JsonNode concurrentRequests = latest("run.googleapis.com/container/max_request_concurrencies", "ALIGN_PERCENTILE_95", "REDUCE_MAX");
            JsonNode requests = latest("run.googleapis.com/request_count", "ALIGN_SUM", "REDUCE_SUM");
            Double cpuPct = ratio(cpu), memoryPct = ratio(memory);
            Double instanceCount = value(instances), concurrent = value(concurrentRequests), requestCount = value(requests);
            out.put("available", true); out.put("cpuPercent", percent(cpuPct)); out.put("memoryPercent", percent(memoryPct));
            out.put("instanceCount", instanceCount == null ? null : instanceCount.intValue());
            out.put("maxConcurrentRequests", concurrent == null ? null : concurrent.intValue());
            out.put("requestsLastFiveMinutes", requestCount == null ? null : requestCount.longValue());
            Map<String, Object> database = databaseMetrics();
            out.put("database", database);
            List<String> alerts = new ArrayList<>();
            if (cpuPct != null && cpuPct >= .80) alerts.add("Backend CPU is above 80%; consider increasing CPU allocation.");
            if (memoryPct != null && memoryPct >= .80) alerts.add("Backend memory is above 80%; consider increasing memory allocation.");
            if (concurrent != null && concurrent >= concurrency * .8) alerts.add("Request concurrency is near the per-instance limit; consider lowering concurrency or increasing the instance limit.");
            if (instanceCount != null && maxInstances > 0 && instanceCount >= maxInstances) alerts.add("Cloud Run is at its configured maximum instance count; increase the maximum if load remains high.");
            if (database.get("available") == Boolean.TRUE) {
                Double dbCpu = (Double) database.get("cpuPercent"), dbMemory = (Double) database.get("memoryPercent");
                if (dbCpu != null && dbCpu >= 80) alerts.add("Cloud SQL CPU is above 80%; review query load and consider a larger database tier.");
                if (dbMemory != null && dbMemory >= 80) alerts.add("Cloud SQL memory is above 80%; review database memory pressure and consider a larger tier.");
            }
            out.put("alerts", alerts); out.put("status", alerts.isEmpty() ? "healthy" : "scale_review");
            out.put("sampleWindow", "Last 5 minutes"); out.put("refreshedAt", Instant.now().toString());
            return cacheMetrics(out);
        } catch (Exception e) {
            log.warn("Unable to read Cloud Monitoring metrics: {}", e.toString());
            out.put("available", false);
            out.put("message", "Cloud Monitoring request failed: " + errorMessage(e)
                    + ". Check that the Monitoring API is enabled and the runtime service account has Monitoring Viewer access.");
            return cacheMetrics(out);
        }
    }

    private Map<String, Object> databaseMetrics() {
        Map<String, Object> result = new LinkedHashMap<>();
        if (sqlInstance.isBlank()) return unavailable(result, "Cloud SQL instance is not configured.");
        try {
            String instanceName = sqlInstance.substring(sqlInstance.lastIndexOf(':') + 1);
            String databaseId = projectId + ":" + instanceName;
            Double cpu = ratio(latestSql("cloudsql.googleapis.com/database/cpu/utilization", "ALIGN_MEAN", databaseId));
            Double memory = ratio(latestSql("cloudsql.googleapis.com/database/memory/utilization", "ALIGN_MEAN", databaseId));
            Double connections = value(latestSql("cloudsql.googleapis.com/database/postgresql/num_backends", "ALIGN_MAX", "REDUCE_SUM", databaseId));
            result.put("available", true); result.put("cpuPercent", percent(cpu)); result.put("memoryPercent", percent(memory));
            result.put("connections", connections == null ? null : connections.intValue());
            return result;
        } catch (Exception e) {
            log.warn("Unable to read Cloud SQL metrics: {}", e.toString());
            result.put("available", false); result.put("message", "Cloud SQL Monitoring request failed: " + errorMessage(e)
                    + ". Verify the instance name, Monitoring API, and Monitoring Viewer access.");
            return result;
        }
    }

    private JsonNode latest(String metric, String aligner) throws Exception { return latest(metric, aligner, ""); }

    private JsonNode latest(String metric, String aligner, String reducer) throws Exception {
        Instant end = Instant.now(), start = end.minusSeconds(300);
        String filter = "metric.type=\"" + metric + "\" AND resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"" + service + "\" AND resource.labels.location=\"" + region + "\"";
        String url = "https://monitoring.googleapis.com/v3/projects/" + enc(projectId) + "/timeSeries?filter=" + enc(filter)
                + "&interval.startTime=" + enc(start.toString()) + "&interval.endTime=" + enc(end.toString())
                + "&aggregation.alignmentPeriod=300s&aggregation.perSeriesAligner=" + aligner
                + (reducer.isEmpty() ? "" : "&aggregation.crossSeriesReducer=" + reducer);
        return get(url);
    }

    private JsonNode latestSql(String metric, String aligner, String databaseId) throws Exception {
        return latestSql(metric, aligner, "", databaseId);
    }

    private JsonNode latestSql(String metric, String aligner, String reducer, String databaseId) throws Exception {
        Instant end = Instant.now(), start = end.minusSeconds(300);
        String filter = "metric.type=\"" + metric + "\" AND resource.type=\"cloudsql_database\" AND resource.labels.database_id=\"" + databaseId + "\"";
        String url = "https://monitoring.googleapis.com/v3/projects/" + enc(projectId) + "/timeSeries?filter=" + enc(filter)
                + "&interval.startTime=" + enc(start.toString()) + "&interval.endTime=" + enc(end.toString())
                + "&aggregation.alignmentPeriod=300s&aggregation.perSeriesAligner=" + aligner
                + (reducer.isEmpty() ? "" : "&aggregation.crossSeriesReducer=" + reducer);
        return get(url);
    }

    private synchronized Map<String, Object> costs() {
        if (cachedCosts != null && System.currentTimeMillis() - costsCachedAt <
                (Boolean.TRUE.equals(cachedCosts.get("available")) ? 900_000 : 15_000)) return cachedCosts;
        Map<String, Object> out = new LinkedHashMap<>();
        if (billingTable.isBlank()) {
            out.put("available", false);
            out.put("message", "Billing export is not connected. Enable Cloud Billing export to BigQuery, then configure CLOUD_BILLING_EXPORT_TABLE and grant the backend service account BigQuery Job User and dataset Data Viewer access.");
            out.put("setupRequired", true);
            return cacheCosts(out);
        }
        if (!billingTable.matches("[A-Za-z0-9_-]+\\.[A-Za-z0-9_]+\\.[A-Za-z0-9_]+")) {
            out.put("available", false); out.put("message", "Billing export table must use project.dataset.table format."); return cacheCosts(out);
        }
        String jobProject = queryProject.isBlank() ? projectId : queryProject;
        if (jobProject.isBlank()) { out.put("available", false); out.put("message", "Set the Cloud project ID for BigQuery query jobs."); return cacheCosts(out); }
        try {
            String sql = "SELECT service.description AS service, sku.description AS sku, currency, "
                    + "SUM(cost) + SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c), 0)) AS net_cost "
                    + "FROM `" + billingTable + "` WHERE usage_start_time >= TIMESTAMP_TRUNC(CURRENT_TIMESTAMP(), MONTH) "
                    + "AND project.id = @project_id GROUP BY service, sku, currency ORDER BY net_cost DESC LIMIT 100";
            String[] tableParts = billingTable.split("\\.", 3);
            JsonNode dataset = get("https://bigquery.googleapis.com/bigquery/v2/projects/" + enc(tableParts[0])
                    + "/datasets/" + enc(tableParts[1]));
            Map<String, Object> body = new LinkedHashMap<>();
            body.put("query", sql); body.put("useLegacySql", false); body.put("timeoutMs", 10000);
            body.put("maximumBytesBilled", "1000000000"); body.put("parameterMode", "NAMED");
            body.put("queryParameters", List.of(Map.of("name", "project_id", "parameterType", Map.of("type", "STRING"),
                    "parameterValue", Map.of("value", projectId))));
            if (!dataset.path("location").asText().isBlank()) body.put("location", dataset.path("location").asText());
            JsonNode response = post("https://bigquery.googleapis.com/bigquery/v2/projects/" + enc(jobProject) + "/queries", body);
            if (!response.path("jobComplete").asBoolean(false)) throw new IllegalStateException("BigQuery query exceeded its time limit");
            List<Map<String, Object>> rows = new ArrayList<>(); double total = 0; String currency = "";
            for (JsonNode row : response.path("rows")) {
                JsonNode fields = row.path("f");
                String serviceName = fields.path(0).path("v").asText("Unknown");
                String skuName = fields.path(1).path("v").asText("Unknown");
                currency = fields.path(2).path("v").asText(currency);
                double amount = fields.path(3).path("v").asDouble(0); total += amount;
                rows.add(Map.of("service", serviceName, "sku", skuName, "currency", currency, "cost", amount));
            }
            out.put("available", true); out.put("period", "Current month to date"); out.put("currency", currency);
            out.put("total", total); out.put("lineItems", rows); out.put("asOf", Instant.now().toString());
            out.put("note", "Costs are grouped by service and SKU. Billing export data can be delayed.");
            return cacheCosts(out);
        } catch (Exception e) {
            log.warn("Unable to read BigQuery billing export: {}", e.toString());
            out.put("available", false); out.put("message", "Billing export query failed: " + errorMessage(e)
                    + ". Verify the configured project.dataset.table, BigQuery API, and runtime service account access."); return cacheCosts(out);
        }
    }

    private JsonNode get(String url) throws Exception { return request("GET", url, null); }
    private JsonNode post(String url, Object body) throws Exception { return request("POST", url, mapper.writeValueAsString(body)); }
    private JsonNode request(String method, String url, String body) throws Exception {
        GoogleCredentials credentials = GoogleCredentials.getApplicationDefault().createScoped(SCOPE);
        credentials.refreshIfExpired();
        HttpRequest.Builder builder = HttpRequest.newBuilder(URI.create(url)).timeout(java.time.Duration.ofSeconds(12))
                .header("Authorization", "Bearer " + credentials.getAccessToken().getTokenValue())
                .header("Content-Type", "application/json");
        if (body == null) builder.GET(); else builder.POST(HttpRequest.BodyPublishers.ofString(body));
        HttpResponse<String> response = http.send(builder.build(), HttpResponse.BodyHandlers.ofString());
        if (response.statusCode() < 200 || response.statusCode() >= 300) {
            String detail;
            try { detail = mapper.readTree(response.body()).path("error").path("message").asText(); }
            catch (Exception ignored) { detail = ""; }
            if (detail.isBlank()) detail = response.body();
            if (detail.length() > 1000) detail = detail.substring(0, 1000);
            throw new IllegalStateException("Google API HTTP " + response.statusCode() + ": " + detail);
        }
        return mapper.readTree(response.body());
    }
    private static String errorMessage(Exception e) {
        String message = e.getMessage();
        return message == null || message.isBlank() ? e.toString() : message;
    }
    private static String enc(String value) { return URLEncoder.encode(value, StandardCharsets.UTF_8); }
    private static Map<String, Object> unavailable(Map<String, Object> out, String message) { out.put("available", false); out.put("message", message); return out; }
    private Map<String, Object> cacheMetrics(Map<String, Object> value) { cachedMetrics = java.util.Collections.unmodifiableMap(new LinkedHashMap<>(value)); metricsCachedAt = System.currentTimeMillis(); return cachedMetrics; }
    private Map<String, Object> cacheCosts(Map<String, Object> value) { cachedCosts = java.util.Collections.unmodifiableMap(new LinkedHashMap<>(value)); costsCachedAt = System.currentTimeMillis(); return cachedCosts; }
    private static Double value(JsonNode series) {
        JsonNode ts = series.path("timeSeries"); if (!ts.isArray() || ts.isEmpty()) return null;
        double max = Double.NEGATIVE_INFINITY;
        for (JsonNode item : ts) for (String kind : List.of("doubleValue", "int64Value")) {
            JsonNode v = item.path("points").path(0).path("value").path(kind);
            if (!v.isMissingNode() && !v.isNull()) max = Math.max(max, v.asDouble());
        }
        for (JsonNode item : ts) {
            JsonNode mean = item.path("points").path(0).path("value").path("distributionValue").path("mean");
            if (!mean.isMissingNode() && !mean.isNull()) max = Math.max(max, mean.asDouble());
        }
        return max == Double.NEGATIVE_INFINITY ? null : max;
    }
    private static Double ratio(JsonNode series) { Double value = value(series); return value == null ? null : value; }
    private static Double percent(Double value) { return value == null ? null : Math.round(value * 10000.0) / 100.0; }
}
