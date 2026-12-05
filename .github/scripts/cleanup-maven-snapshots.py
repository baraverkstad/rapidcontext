#!/usr/bin/env python

import argparse
from datetime import datetime
from itertools import count
import json
import os
import re
import sys
from urllib.parse import quote
from urllib.request import HTTPRedirectHandler, Request, build_opener


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def cleanup(owner, token, api_url, dry_run):
    if not owner or not token:
        raise ValueError("GITHUB_REPOSITORY_OWNER and GITHUB_TOKEN are required")

    package = "org.rapidcontext.rapidcontext-api"
    endpoint = f"{api_url.rstrip('/')}/orgs/{quote(owner, safe='')}/packages/maven/{package}/versions"
    headers = {
        "Accept": "application/vnd.github+json",
        "Authorization": f"Bearer {token}",
        "X-GitHub-Api-Version": "2026-03-10",
    }
    opener = build_opener(NoRedirect())

    def request(url, method="GET"):
        return opener.open(Request(url, headers=headers, method=method), timeout=30)

    snapshots = {}
    # Deletions move the pagination offsets, so finish listing first.
    for page in count(1):
        with request(f"{endpoint}?state=active&per_page=100&page={page}") as response:
            versions = json.load(response)
            has_next = re.search(r'>;\s*rel="next"', response.headers.get("Link", ""))
        if not isinstance(versions, list):
            raise ValueError("Expected a list of GitHub package versions")
        for version in versions:
            name = version["name"]
            if name.endswith("-SNAPSHOT"):
                id_ = version["id"]
                if type(id_) is not int or id_ <= 0 or id_ in snapshots:
                    raise ValueError("Invalid or duplicate snapshot ID")
                try:
                    created = datetime.fromisoformat(version["created_at"])
                    if created.tzinfo is None:
                        raise ValueError("Missing timezone")
                except (KeyError, TypeError, ValueError) as error:
                    raise ValueError(f"Invalid creation date for snapshot {id_}") from error
                snapshots[id_] = (created, id_, name)
        if not has_next:
            break

    if not snapshots:
        print("No Maven snapshots found")
        return

    latest, *older = sorted(snapshots.values(), reverse=True)
    _, id_, name = latest
    print(f"Keeping {name} ({id_})")
    for _, id_, name in older:
        if dry_run:
            print(f"Would delete {name} ({id_})")
        else:
            request(f"{endpoint}/{id_}", "DELETE").close()
            print(f"Deleted {name} ({id_})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Delete all but the newest Maven snapshot")
    parser.add_argument("--dry-run", action="store_true")
    try:
        cleanup(
            os.getenv("GITHUB_REPOSITORY_OWNER"),
            os.getenv("GITHUB_TOKEN"),
            os.getenv("GITHUB_API_URL", "https://api.github.com"),
            parser.parse_args().dry_run,
        )
    except (AttributeError, KeyError, OSError, TypeError, ValueError) as error:
        sys.exit(str(error))
