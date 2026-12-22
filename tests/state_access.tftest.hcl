mock_provider "aws" {}

variables {
  github_org    = { name = "Example-Org", id = "1234567" }
  repo_defaults = { default_branch = "main" }

  github_repos = [
    { repo_name = "with-state", repo_id = "9876541", state_account = "state" },
    {
      repo_name             = "no-state"
      repo_id               = "9876542"
      s3_state_access       = false
      assume_existing_roles = { tests = "TestRole" }
    },
    # A state_account inherited or left on the entry must not bring access back.
    {
      repo_name       = "no-state-custom-role"
      repo_id         = "9876543"
      s3_state_access = false
      state_account   = "state"
    },
    { repo_name = "login-only", repo_id = "9876544", s3_state_access = false },
  ]

  account_ids = { state = "222222222222", tests = "111111111111" }

  custom_roles = { tests = { Deploy = { policy_arns = [], trusted_oidc_repos = ["no-state-custom-role"] } } }
}

run "grants_only_other_roles" {
  command = plan

  assert {
    condition     = jsondecode(aws_iam_role_policy.github_oidc_assume_roles["with-state"].policy).Statement[0].Resource == ["arn:aws:iam::222222222222:role/oidc-s3-state-with-state"]
    error_message = "state access must stay on by default"
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.github_oidc_assume_roles["no-state"].policy).Statement[0].Resource == ["arn:aws:iam::111111111111:role/TestRole"]
    error_message = "s3_state_access = false must remove the state role and nothing else"
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.github_oidc_assume_roles["no-state-custom-role"].policy).Statement[0].Resource == ["arn:aws:iam::111111111111:role/oidc-custom-tests--Deploy"]
    error_message = "s3_state_access = false must win over state_account and keep custom roles"
  }
}

run "no_policy_without_roles" {
  command = plan

  assert {
    condition     = toset(keys(aws_iam_role_policy.github_oidc_assume_roles)) == toset(["with-state", "no-state", "no-state-custom-role"])
    error_message = "a repo with nothing to assume must get no inline policy"
  }

  assert {
    condition     = contains(keys(aws_iam_role.github_oidc), "login-only")
    error_message = "a repo with nothing to assume must still get its OIDC role"
  }
}

run "outputs_leave_out_state" {
  command = plan

  assert {
    condition     = keys(output.sub_account_inputs["state"].repos) == ["with-state"]
    error_message = "the state account must only create state roles for repos with state access"
  }

  assert {
    condition     = keys(output.s3_state_role_names) == ["with-state"] && keys(output.state_prefixes) == ["with-state"]
    error_message = "state outputs must only list repos with state access"
  }

  assert {
    condition     = output.workflow_config["no-state"].state_role_arn == null && output.workflow_config["no-state"].state_prefix == null
    error_message = "workflow_config must not advertise a state role that does not exist"
  }
}
