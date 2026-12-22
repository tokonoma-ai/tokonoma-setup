"""Check the planned EKS resources because the child module omits subnet outputs."""

import json
import subprocess
import sys

control = ["subnet-10000001", "subnet-10000002", "subnet-10000003"]
workloads = ["subnet-20000001", "subnet-20000002", "subnet-20000003"]
expected = {
    "private_cluster_in_existing_network": (control, workloads),
    "first_two_workload_zones": (control, ["subnet-20000001", "subnet-20000003", "subnet-20000004"]),
    "two_zones_without_az_count": (control[:2], workloads[1:]),
    "optional_load_balancers_without_managed_network": (control, workloads),
    "managed_workers_in_one_zone": (control, control[:1]),
}

command = ["terraform", "test", "-json", "-verbose", "-filter=tests/existing_network.tftest.hcl"]
failures = []
with subprocess.Popen(command, stdout=subprocess.PIPE) as terraform:
    for line in terraform.stdout:
        event = json.loads(line)
        if event["type"] != "test_plan" or event["@testrun"] not in expected:
            continue

        name = event["@testrun"]
        clusters, workers = [], []
        for resource in event["test_plan"]["resource_changes"]:
            after = resource["change"]["after"]
            if resource["type"] == "aws_eks_cluster":
                clusters.append(sorted(after["vpc_config"][0]["subnet_ids"]))
            elif resource["type"] == "aws_eks_node_group":
                workers.append(sorted(after["subnet_ids"]))

        cluster_ids, worker_ids = expected.pop(name)
        if clusters != [cluster_ids] or workers != [worker_ids]:
            failures.append(f"{name}: expected cluster {cluster_ids}, workers {worker_ids}, "
                            f"got clusters {clusters}, workers {workers}")
        else:
            print(f"{name}: EKS subnets match")

if terraform.returncode:
    sys.exit("Terraform tests failed. Run terraform test for details.")
if expected:
    failures.append(f"Missing EKS plans: {', '.join(expected)}")
if failures:
    sys.exit("\n".join(failures))
