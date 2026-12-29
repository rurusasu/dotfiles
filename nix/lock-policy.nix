{
  working,
  committed,
  releaseNames,
}:
let
  input = lock: name: lock.nodes.${lock.nodes.${lock.root}.inputs.${name}};
  current = input working "nixpkgs";
  head = input committed "nixpkgs";
  # A direct flake update can drop an upstream fix before the channel catches up.
  older =
    node: other:
    node.original == other.original
    && node.locked ? lastModified
    && other.locked ? lastModified
    && node.locked.lastModified < other.locked.lastModified;
  newest = node: other: if older node other then other else node;
  unresolved = builtins.filter (
    name:
    let
      node = input working name;
    in
    node.locked.url == node.original.url
  ) releaseNames;
in
{
  selectNixpkgs =
    candidate:
    builtins.foldl' newest candidate [
      current
      head
    ];
  check =
    if older current head then
      throw "flake.lock selects an older nixpkgs than HEAD on the same channel. Run 'task update' before installing."
    else if unresolved != [ ] then
      throw "flake.lock still points to a release feed for ${builtins.head unresolved}. Run 'task update' before installing."
    else
      "";
}
