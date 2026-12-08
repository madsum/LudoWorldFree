package com.ludoworldfree.backend.admin;

import java.util.Map;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/admin/cloud")
public class AdminCloudController {
    private final AdminCloudOverviewService cloud;

    public AdminCloudController(AdminCloudOverviewService cloud) { this.cloud = cloud; }

    @GetMapping("/overview")
    public Map<String, Object> overview() { return cloud.overview(); }
}
