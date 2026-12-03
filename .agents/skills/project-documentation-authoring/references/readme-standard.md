# Stage and root README: beyond the headings

Read this when you write or restructure a stage README or the root README. The headings and their order are in `stages/AGENTS.md` ("Stage READMEs"). The content check of each section is in `consistency-checks.md` ("Stage README sections").

## Architecture section

- The diagram is in the README itself: a fenced ASCII block or a Mermaid block. The repo holds no image file for an architecture.
- Below the diagram comes the delta list:

  ```markdown
  - **New in this stage:** <components this stage introduces>
  - **Already available:** <components of earlier stages it builds on>
  - **Value of the integration:** <what the combination gives>
  ```

- Change the diagram in the commit that changes the components.

## Demo section and screenshots

- A `## Demo` section with screenshots has one `### <screen>` subsection per screen: one sentence that says what the screen shows, then the image. Without screenshots it is a short walkthrough: where to click and what the viewer sees.
- Show each component of `## What This Stage Adds` that has a visible surface (the OpenShift AI dashboard, the OpenShift console, Argo CD, a monitoring dashboard), and at least one screen with the result a user gets.
- A screenshot is a PNG file in `images/` in the stage directory. A platform stage numbers its files in reading order (`01-<name>.png`). A workflow stage gives a file a descriptive name: the tool and the screen or the moment it shows.
- Check what the `images/` folder of a stage holds before you add to it. In Stage 060 it is a task folder that builds container images.
- Capture the page in a 16:9 shape, without a loading state unless that state is the point. Nothing the security posture in root `AGENTS.md` forbids in Git may be readable in a screenshot: a token, a key, a private cluster URL.
- Use the administrator view when a component is visible only there (queues, MachineSets). Annotate only when the screenshot alone is ambiguous.
- Retake a screenshot when the screen it shows changes.

## Workflow stage

A workflow stage (110 and later) is a hands-on exercise, written to the developer in the second person.

- The opening says which enterprise concern the exercise answers and where the stage sits on the maturity ladder. `## What You'll Do` summarizes the whole loop in one paragraph.
- Each `## Step N: <action>` is a short numbered list of actions, then `**What you should see:**` with the result the developer can observe, then the screenshot.
- `## Wrap-up` starts with `### What you proved`: the platform points the exercise demonstrated.
- The commands and prompts the developer types belong in the steps. Operating the platform does not.

## Root README

- Keep the section order `README.md` has: the three platform questions, the maturity ladder, the architecture, what the demo shows, how Red Hat and open source make it work; then running the workshop, the repository map and the personas; then the product table and the references. Reference tables come after the narrative.
- Each opening section starts from the question an enterprise asks and then names the platform layer that answers it. It does not open with a product list.
- The architecture is one ASCII diagram of the three layers: Enterprise Application Platform, Private AI Platform, Hybrid Cloud Platform. A new platform capability is added to its layer.
- `## What The Demo Shows` has two parts, building the platform and the developer workflows. Each has a positioning sentence and a table with one line per stage: its link and its intent. The detail is in the stage README.
- `## Running The Workshop` holds the clone, the `.env` setup, the ordered stage scripts and the links to `docs/`. No recovery steps and no explanation of script internals.
- The root README says once that the workshop does not claim regulatory compliance. Trust boundaries and upstream projects are per stage, not in the root README.
