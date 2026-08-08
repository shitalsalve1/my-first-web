# 1. Create the blank .NET Solution file
# (We are naming it VerticalSlice to match the video's screenshot)
dotnet new sln -n VerticalSlice

# 2. Create the ASP.NET Core Web API project inside the src folder
dotnet new webapi -n Web.Api -o src/Web.Api

# 3. Add the new Web API project to your solution
dotnet sln add src/Web.Api/Web.Api.csproj


# 1. Navigate to the src directory
cd src

# 2. Scaffold a new React project using Vite and TypeScript
npm create vite@latest Web.App -- --template react-ts

# 3. Navigate into the new frontend folder and install dependencies
cd Web.App
npm install


# 1. Initialize the git repository
git init

# 2. Add your new .gitignore and the skeleton files we created earlier
git add .

# 3. Make your first commit
git commit -m "chore: initial monorepo setup with docker and gitignore"

# 4. Rename the default branch to 'main' (if it defaulted to 'master')
git branch -M main

dotnet add package Npgsql.EntityFrameworkCore.PostgreSQL
dotnet add package Microsoft.EntityFrameworkCore.Design
dotnet add package Microsoft.EntityFrameworkCore.Tools


dotnet add package Swashbuckle.AspNetCore
dotnet add package Microsoft.AspNetCore.OpenApi


Start your application. Then open your browser and navigate to http://localhost:5000/swagger. You will see a beautiful dashboard listing your /register, /login, and /dashboard endpoints where you can type in values and execute them directly from the browser.