%{
  configs: [
    %{
      name: "default",
      files: %{
        included: ["lib/", "test/"],
        excluded: [~r"/_build/", ~r"/deps/"]
      },
      strict: true,
      checks: %{
        disabled: [
          # core_components.ex is generated Phoenix code — skip nested-module alias check
          {Credo.Check.Design.AliasUsage,
           files: %{included: ["lib/rpd_reader_web/components/core_components.ex"]}}
        ]
      }
    }
  ]
}
