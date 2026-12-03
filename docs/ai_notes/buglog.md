# Bug Log

- PRIORITY: The editor needs to sync the editor content with the file system, if the editor content changes and that note is linked to the file system. I don't even know if this is already in place since I'm too broke to subscribe to my own app.
- The snippets sometimes don't expand for components, like in this syntax specifically, it won't expand between a code block and the youtube component, but it exapnds fine after the youtube component. If this becomes to cumbersome with tree-sitter alone, let me know and we can begin work on the LSP, but that's a big task and I'm broke, so I may only be able to afford access to you for a month.

````
```python -- title="my_title.py"
def gamma(beta):
    return 1 / np.sqrt(1 - beta**2)
```

It fails to expand here

<Youtube
url="..."
sidebar
right
/>

but expands find here.
````

- We need better math snippets. For one, `xyz**` should expand into `xyz^{<cursor here>}`, similar to the `**` exponent operator in most programming languages.
