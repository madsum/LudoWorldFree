package com.ludoworldfree.backend.admin;

import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.servlet.view.RedirectView;

@Controller
public class AdminUiController {
    @GetMapping({"/", "/admin"})
    public RedirectView adminPortal() {
        return new RedirectView("/admin/");
    }

    @GetMapping("/admin/")
    public String adminPortalIndex() {
        return "forward:/admin/index.html";
    }
}
