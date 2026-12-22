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
    "private_api_only": (control, workloads),
}
# Runs not listed keep the public endpoint and add no rule for the private one.
private_api = {"private_api_only": [["10.0.8.0/24"]]}

command = ["terraform", "test", "-json", "-verbose", "-filter=tests/existing_network.tftest.hcl"]
failures = []
with subprocess.Popen(command, stdout=subprocess.PIPE) as terraform:
    for line in terraform.stdout:
        event = json.loads(line)
        if event["type"] != "test_plan" or event["@testrun"] not in expected:
            continue

        name = event["@testrun"]
        clusters, workers, public, api_rules = [], [], [], []
        for resource in event["test_plan"]["resource_changes"]:
            after = resource["change"]["after"]
            if resource["type"] == "aws_eks_cluster":
                clusters.append(sorted(after["vpc_config"][0]["subnet_ids"]))
                public.append(after["vpc_config"][0]["endpoint_public_access"])
            elif resource["type"] == "aws_eks_node_group":
                workers.append(sorted(after["subnet_ids"]))
            elif resource["address"].endswith('.aws_security_group_rule.cluster["ingress_private_api"]'):
                api_rules.append(after["cidr_blocks"])

        cluster_ids, worker_ids = expected.pop(name)
        if clusters != [cluster_ids] or workers != [worker_ids]:
            failures.append(f"{name}: expected cluster {cluster_ids}, workers {worker_ids}, "
                            f"got clusters {clusters}, workers {workers}")
        elif public != [name not in private_api] or api_rules != private_api.get(name, []):
            failures.append(f"{name}: got public endpoint {public}, private API rules {api_rules}")
        else:
            print(f"{name}: EKS subnets and API access match")

if terraform.returncode:
    sys.exit("Terraform tests failed. Run terraform test for details.")
if expected:
    failures.append(f"Missing EKS plans: {', '.join(expected)}")
if failures:
    sys.exit("\n".join(failures))
