# Service Level Agreement

**Project:** ITMO-444 Resume Builder Final Project

---

## 1. Service description

The service lets a user upload a resume and a job description. It returns a resume rewritten for that job. It has two tiers behind one Application Load Balancer (ALB):

| Tier | ALB port | What it does |
|------|----------|--------------|
| **Uploader** | 8080 | Accepts the resume and job description. Calls Gemini (`gemini-3.1-flash-lite`) and checks its output. Stores the result in S3 under `resumes/`. |
| **Viewer** | 8081 | Shows a stored resume by its ID. Offers a `.docx` download. Emails the user a link through Amazon SNS. |

Supporting services: Amazon S3 (storage), SSM Parameter Store (Gemini API key), Amazon SNS (email), and the Google Gemini API (text generation).

## 2. Service level objectives (SLOs)

| # | Metric | Target | How it is measured |
|---|--------|--------|--------------------|
| 1 | **Monthly availability**: each tier answers its ALB health check (`GET /`) | **99.0 %** (about 7 h 18 m of allowed downtime per 30-day month) | ALB target-group health: `HealthyHostCount` ≥ 1 |
| 2 | **Recovery time**: from an instance failing to a healthy replacement serving traffic | **≤ 180 seconds** (`RECOVERY_SLO_SECONDS`) | Time from a target turning unhealthy until a new target turns healthy |
| 3 | **Viewer response time**: loading an existing resume page | 95 % of requests in **≤ 2 seconds** | ALB `TargetResponseTime`, viewer target group |
| 4 | **Upload processing time**: upload until the finished resume appears | 95 % of requests in **≤ 30 seconds**. Hard limit of **45 seconds**, after which the user gets an error. | ALB `TargetResponseTime`, uploader target group |
| 5 | **Email delivery**: link email sent to a confirmed address | **≤ 5 minutes** after the user asks for it | SNS `NumberOfNotificationsDelivered` |
| 6 | **Data retention**: generated resumes | Kept for **at least 24 hours**, then deleted automatically | S3 lifecycle rule "Delete old resumes" (`resumes/`, 1 day) |

### How the design supports these targets
- **Self-healing:** each tier runs in its own Auto Scaling Group (min 1, max 1, desired 1) that spans two AZs. The ALB checks health every 10 s and marks a target unhealthy after 2 failed checks (about 20 s). The ASG then replaces it. A new instance has a 120 s grace period, so the total stays within the 180 s recovery target.
- **Stateless instances:** finished resumes live in S3, not in memory. A replaced instance loses no user data.
- **Fail-fast timeouts:** the uploader stops waiting for Gemini at 45 s, before the ALB's 60 s idle timeout. The user gets a clear error instead of a hung request.

## 3. Service limits

| Limit | Value |
|-------|-------|
| Maximum size per uploaded file | 100 KB |
| Files per request | 2 (resume + job description) |
| Maximum text per file sent to the AI | 30,000 characters |
| Viewer form body size | 2 KB |
| Resume link lifetime | About 1 day (S3 lifecycle) |

Requests over these limits are rejected with an error message and do not count as downtime.

## 4. Exclusions

The following do not count against the availability or performance targets:

1. **Third-party outages:** Gemini API errors, rate limits or slowdowns. The uploader shows "the AI service couldn't be reached," and the site itself stays up.
2. **AWS regional events** affecting us-east-2 or both AZs at once.
3. **Planned maintenance:** redeploying the stack with `create_app_stack.sh` or tearing it down with `delete_app_stack.sh` / `cleanup_project.sh`.
4. **User-side issues:** an unconfirmed SNS subscription, mail sent to spam, invalid file types, or a requested link that has already expired.
5. **AI output quality.** The service checks that the output is well-formed and uses only facts from the resume. It does not guarantee how good the rewrite is.
6. **Misconfiguration outside the stack**, such as manual changes to IAM roles, the SSM parameter or the SNS topic.

## 5. Security and data handling

- The Gemini API key is stored in SSM Parameter Store. Only the uploader IAM role can read it. It is never in user-data or source code.
- The uploader role can only write to `s3://<bucket>/resumes/*`. The viewer role can only read from it and has no `s3:ListBucket`. Without that permission, nobody can list or enumerate other users' resumes.
- An SNS filter policy makes sure each user only gets emails for their own address.
- App instances accept traffic only from the ALB security group.
- Resumes are deleted automatically after about 1 day.
- **Known limitation:** the ALB listeners use plain HTTP. A production version would add HTTPS (ACM certificate) before handling real personal data.

## 6. Monitoring and incident response

| Severity | Example | Response target |
|----------|---------|-----------------|
| **Sev 1 – Outage** | A tier has 0 healthy targets for more than 180 s | Investigate within 1 hour. Redeploy the stack if the ASG has not recovered. |
| **Sev 2 – Degraded** | Gemini failing, emails not sending, response times over target | Investigate within 1 business day |
| **Sev 3 – Minor** | Cosmetic or single-user issue | Fix in the next deployment |

Where to look: ALB target-group health, ASG activity history, and the app logs on the instance (`journalctl`). The F2 tests showed that the logs clearly name IAM failures, such as a missing `ssm:GetParameter` or `sns:Publish` permission.

## 7. Remedies

This is a course project with no paying customers, so there are no service credits. If an SLO is missed, the response is a written root-cause note and a fix in the deployment scripts.

## 8. Review

This SLA is reviewed whenever the architecture changes, for example raising the ASG maximum above 1, adding HTTPS or changing the AI model.
