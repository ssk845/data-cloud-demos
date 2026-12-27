# Data Cloud demos

Demo code from the **Data Cloud** YouTube channel, where I show how data and AI
platforms actually work, with real code you can run yourself.

Each video with a demo has its own folder, with its own README, infrastructure and
scripts. Its pipelines live in `.github/workflows/`, named after the folder, and only
run when that folder changes.

| # | Video | Folder | What it covers |
|---|---|---|---|
| 01 | [One Setting Cut My Vector Query Cost 20x](https://youtu.be/E2MkFgrCHPM)] | [01-cosmos-vector-cicd](01-cosmos-vector-cicd/) | Vector search in Azure Cosmos DB for NoSQL, deployed with Terraform and GitHub Actions, measuring the cost of a vector index |

> These are learning demos, not production guidance. They use made-up data and are
> meant for a subscription you use for experiments.

## Using a demo

1. Fork this repo.
2. Open the demo's folder and follow its README. Each one lists what you need, how to
   set it up, and how to clean up afterwards, so nothing keeps billing you.
